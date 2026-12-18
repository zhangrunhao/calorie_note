import XCTest

@MainActor
final class LedgerTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testCreateAndRelaunch() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        addEnergy("600", to: app)
        assertAmount("600", in: app, id: "entry.known")
        app.buttons["entry.done"].tap()
        assertAmount("600", in: app)
        app.terminate()

        let reopened = TestApp.launch(id: run)
        assertAmount("600", in: reopened)
        let rows = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("未命名"))
        reopened.terminate()

        let fresh = TestApp.launch(id: UUID())
        assertAmount("—", in: fresh)
        fresh.terminate()
    }

    func testOffDayStaysVisibleAfterValidation() {
        let app = TestApp.launch(id: UUID())
        assertAmount("—", in: app)
        app.buttons["day.next"].tap()
        app.buttons["food.open"].tap()
        app.buttons["food.new"].tap()
        app.buttons["food.save"].tap()
        XCTAssertTrue(app.staticTexts["请输入名称或热量，至少填写一项。"].waitForExistence(timeout: 3))
        let date = app.staticTexts["draft.destination"]
        XCTAssertTrue(date.waitForExistence(timeout: 2))
        XCTAssertTrue(date.isHittable && date.label.contains("12月19日"))
        let field = app.textFields["food.kcal"]
        field.tap()
        field.typeText("0")
        app.buttons["food.save"].tap()
        assertAmount("0", in: app, id: "entry.known")
        app.buttons["entry.done"].tap()
        assertAmount("0", in: app)
        XCTAssertTrue(app.staticTexts["明天"].exists)
        app.buttons["day.previous"].tap()
        assertAmount("—", in: app)
        app.terminate()
    }

    func testMoveCancelAndDelete() {
        let run = UUID()
        let first = TestApp.launch(id: run)
        addEnergy("600", to: first)
        assertAmount("600", in: first, id: "entry.known")
        first.buttons["entry.done"].tap()
        assertAmount("600", in: first)
        first.terminate()

        let app = TestApp.launch(id: run)
        assertAmount("600", in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        let id = row.identifier
        row.tap()
        app.buttons["draft.previous"].tap()
        XCTAssertEqual(app.textFields["food.kcal"].value as? String, "600")
        app.buttons["food.cancel"].tap()
        assertAmount("600", in: app)
        XCTAssertTrue(app.staticTexts["今天"].exists)
        row.tap()
        app.buttons["draft.previous"].tap()
        app.buttons["food.save"].tap()
        XCTAssertTrue(app.staticTexts["昨天"].waitForExistence(timeout: 4))
        assertAmount("600", in: app)
        XCTAssertEqual(row.identifier, id)
        app.buttons["day.next"].tap()
        assertAmount("—", in: app)
        XCTAssertFalse(row.exists)
        app.buttons["day.previous"].tap()
        assertAmount("600", in: app)

        row.tap()
        app.buttons["food.delete"].tap()
        // SwiftUI can expose a nested accessibility button with the same ID.
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons.matching(identifier: "delete.cancel").firstMatch.tap()
        app.buttons["food.cancel"].tap()
        assertAmount("600", in: app)
        row.tap()
        app.buttons["food.delete"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons.matching(identifier: "delete.confirm").firstMatch.tap()
        assertAmount("—", in: app)
        app.terminate()

        let reopened = TestApp.launch(id: run)
        XCTAssertTrue(reopened.buttons["day.previous"].waitForExistence(timeout: 5))
        reopened.buttons["day.previous"].tap()
        XCTAssertTrue(reopened.staticTexts["昨天"].waitForExistence(timeout: 3))
        assertAmount("—", in: reopened)
        XCTAssertFalse(reopened.buttons[id].exists)
        reopened.terminate()
    }

    func testNameOnlyDoesNotBecomeZeroAndCanBeCompleted() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        assertAmount("—", in: app)
        app.buttons["food.open"].tap()
        app.buttons["food.new"].tap()
        fill(app.textFields["food.name"], with: "Oats")
        app.buttons["food.save"].tap()
        let missing = app.staticTexts["1 笔热量未填，未计入"]
        XCTAssertTrue(missing.waitForExistence(timeout: 5))
        assertAmount("—", in: app, id: "entry.known")
        app.buttons["entry.done"].tap()
        assertAmount("—", in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        XCTAssertTrue(row.label.contains("Oats") && row.label.contains("未填"))
        let originalID = row.identifier
        row.tap()
        fill(app.textFields["food.kcal"], with: "80")
        app.buttons["food.save"].tap()
        assertAmount("80", in: app)
        XCTAssertEqual(row.identifier, originalID)
        XCTAssertFalse(missing.exists)
        XCTAssertTrue(app.staticTexts["1 笔"].exists)
    }

    func testDuplicateEditsAndMoveRemainIndependent() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        assertAmount("—", in: app)
        app.buttons["food.open"].tap()
        for total in ["150", "300"] {
            app.buttons["food.new"].tap()
            fill(app.textFields["food.name"], with: "Milk")
            fill(app.textFields["food.portion"], with: "250ml")
            fill(app.textFields["food.kcal"], with: "150")
            app.buttons["food.save"].tap()
            assertAmount(total, in: app, id: "entry.known")
        }
        app.buttons["entry.done"].tap()
        assertAmount("300", in: app)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 2)
        let editedID = rows.element(boundBy: 0).identifier
        let originalID = rows.element(boundBy: 1).identifier
        XCTAssertNotEqual(editedID, originalID)
        let edited = app.buttons[editedID]
        let original = app.buttons[originalID]
        edited.tap()
        fill(app.textFields["food.portion"], with: "500ml", replacing: "250ml")
        XCTAssertEqual(app.textFields["food.kcal"].value as? String, "150")
        app.buttons["food.save"].tap()
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        assertAmount("300", in: app)
        XCTAssertTrue(edited.label.contains("500ml") && original.label.contains("250ml"))
        edited.tap()
        fill(app.textFields["food.kcal"], with: "300", replacing: "150")
        app.buttons["food.save"].tap()
        assertAmount("450", in: app)
        XCTAssertTrue(original.label.contains("150") && edited.label.contains("300"))
        edited.tap()
        app.buttons["draft.previous"].tap()
        app.buttons["food.save"].tap()
        assertAmount("300", in: app)
        XCTAssertTrue(app.staticTexts["昨天"].exists && edited.exists && !original.exists)
        app.terminate()

        let reopened = TestApp.launch(id: run)
        defer { reopened.terminate() }
        assertAmount("150", in: reopened)
        XCTAssertTrue(reopened.buttons[originalID].exists && !reopened.buttons[editedID].exists)
        reopened.buttons["day.previous"].tap()
        assertAmount("300", in: reopened)
        XCTAssertTrue(reopened.buttons[editedID].label.contains("500ml") && !reopened.buttons[originalID].exists)
    }

    private func fill(_ field: XCUIElement, with value: String, replacing previous: String = "") {
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        if !previous.isEmpty { XCTAssertEqual(field.value as? String, previous) }
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + value)
        XCTAssertEqual(field.value as? String, value)
    }

    private func addEnergy(_ energy: String, to app: XCUIApplication) {
        let open = app.buttons["food.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        open.tap()
        app.buttons["food.new"].tap()
        let field = app.textFields["food.kcal"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText(energy)
        app.buttons["food.save"].tap()
    }

    private func assertAmount(_ expected: String, in app: XCUIApplication, id: String = "day.known",
                              file: StaticString = #filePath, line: UInt = #line) {
        let amount = app.staticTexts[id]
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let loaded = XCTNSPredicateExpectation(predicate: matches, object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 5), .completed, file: file, line: line)
        XCTAssertEqual(amount.label, expected, file: file, line: line)
    }
}
