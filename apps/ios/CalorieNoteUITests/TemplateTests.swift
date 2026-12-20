import XCTest

@MainActor
final class TemplateTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testManageTemplates() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "苹果", kcal: "60")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 4))
        let originalID = rows.firstMatch.identifier
        let originalLabel = rows.firstMatch.label
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("苹果\n")
        let apple = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '苹果'")).firstMatch
        XCTAssertTrue(apple.waitForExistence(timeout: 4))
        apple.press(forDuration: 1)
        let promote = app.buttons["加入常用"]
        XCTAssertTrue(promote.waitForExistence(timeout: 3))
        promote.tap()
        let historyRow = app.buttons["history.row"]
        XCTAssertTrue(app.buttons["template.row"].waitForExistence(timeout: 4))
        XCTAssertFalse(historyRow.exists)

        app.buttons["管理"].tap()
        verifyConflictAndRename(in: app)
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "苹果")
        XCTAssertFalse(app.buttons["添加桃"].exists)
        XCTAssertFalse(app.buttons["添加香梨"].exists)
        historyRow.press(forDuration: 1)
        promote.tap()
        XCTAssertTrue(app.staticTexts["0 项"].waitForExistence(timeout: 4))
        XCTAssertFalse(historyRow.exists)
        deleteReaddedTemplate(in: app)
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4))
        XCTAssertTrue(historyRow.label.contains("苹果"))
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.buttons[originalID].waitForExistence(timeout: 4))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(app.buttons[originalID].label, originalLabel)
        XCTAssertEqual(app.staticTexts["day.known"].label, "60")
    }

    private func editRow(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(format: "identifier == 'template.edit' AND label BEGINSWITH %@", name)
        return app.buttons.matching(predicate).firstMatch
    }

    private func verifyConflictAndRename(in app: XCUIApplication) {
        app.buttons["template.new"].tap()
        let name = app.textFields["template.name"]
        let kcal = app.textFields["template.kcal"]
        let save = app.buttons["template.save"]
        XCTAssertFalse(app.textFields["template.portion"].exists)
        XCTAssertFalse(app.staticTexts["记录日期"].exists)
        XCTAssertFalse(app.staticTexts["备注"].exists)
        name.tap()
        name.typeText("梨")
        save.tap()
        let pear = editRow("梨", in: app)
        XCTAssertTrue(pear.waitForExistence(timeout: 4))
        pear.tap()
        name.tap()
        name.typeText(XCUIKeyboardKey.delete.rawValue + "苹果")
        kcal.tap()
        kcal.typeText("60")
        save.tap()
        XCTAssertTrue(app.staticTexts["该食物已在常用模板中"].exists)
        XCTAssertEqual(name.value as? String, "苹果")
        XCTAssertEqual(kcal.value as? String, "60")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "香梨")
        save.tap()
        XCTAssertTrue(editRow("香梨", in: app).waitForExistence(timeout: 4))
        editRow("苹果", in: app).tap()
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "桃")
        save.tap()
        app.buttons["template.done"].tap()
    }

    private func deleteReaddedTemplate(in app: XCUIApplication) {
        app.buttons["管理"].tap()
        XCTAssertTrue(editRow("香梨", in: app).waitForExistence(timeout: 4))
        let done = app.buttons["template.done"]
        editRow("苹果", in: app).tap()
        app.buttons["template.delete"].tap()
        app.alerts.firstMatch.buttons.matching(identifier: "template.confirm").firstMatch.tap()
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: done)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 4), .completed)
        XCTAssertFalse(editRow("苹果", in: app).exists)
        done.tap()
    }
}
