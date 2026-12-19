import XCTest

@MainActor
final class WeightTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testConfirmWeight() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        let open = app.buttons["weight.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        open.tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["无标签"].exists)
        field.typeText("65.2")
        let save = app.buttons["weight.save"]
        save.tap()
        let morning = app.staticTexts["morning.kg"]
        XCTAssertTrue(morning.waitForExistence(timeout: 4))
        XCTAssertEqual(morning.label, "65.2")
        open.tap()
        field.typeText("65.8")
        app.buttons["晚重"].tap()
        save.tap()
        XCTAssertEqual(app.staticTexts["night.kg"].label, "65.8")
        open.tap()
        field.typeText("65.35")
        save.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS '65.2'")).firstMatch.exists)
        alert.buttons.matching(identifier: "weight.keep").firstMatch.tap()
        XCTAssertEqual(field.value as? String, "65.35")
        app.buttons["weight.cancel"].tap()
        XCTAssertEqual(morning.label, "65.2")
        open.tap()
        field.typeText("65.35")
        save.tap()
        alert.buttons.matching(identifier: "weight.replace").firstMatch.tap()
        XCTAssertEqual(morning.label, "65.35")
        XCTAssertEqual(app.staticTexts["night.kg"].label, "65.8")
        app.terminate()
        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        XCTAssertEqual(reopened.staticTexts["morning.kg"].label, "65.35")
        XCTAssertEqual(reopened.staticTexts["night.kg"].label, "65.8")
    }

    func testWeightCalendarKeepsDraft() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["weight.open"].tap()
        let field = app.textFields["weight.kg"]
        field.typeText("62.05")
        app.buttons["晚重"].tap()
        app.buttons["weight.date"].tap()
        app.buttons["calendar.2026-12-17"].tap()
        XCTAssertEqual(field.value as? String, "62.05")
        app.buttons["weight.save"].tap()
        XCTAssertTrue(app.staticTexts["昨天"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["night.kg"].label, "62.05")
        XCTAssertEqual(app.staticTexts["morning.kg"].label, "未记录")
        app.buttons["day.next"].tap()
        XCTAssertEqual(app.staticTexts["night.kg"].label, "未记录")
    }
}
