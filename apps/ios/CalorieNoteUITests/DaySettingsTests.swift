import XCTest

@MainActor
final class DaySettingsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testNoteAndSingleTarget() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        let details = app.buttons["day.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.tap()
        let note = app.descendants(matching: .any)["detail.note"].firstMatch
        note.tap()
        note.typeText("测试备注")
        app.buttons["收起键盘"].tap()
        let single = app.textFields["day.target"]
        single.tap()
        single.typeText("1800")
        app.buttons["settings.save"].tap()
        XCTAssertTrue(details.waitForExistence(timeout: 4))
        XCTAssertEqual(details.value as? String, "有当天备注")
        XCTAssertFalse(app.staticTexts["测试备注"].exists)
        app.terminate()

        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        reopened.buttons["goal.open"].tap()
        XCTAssertEqual(reopened.textFields["day.target"].value as? String, "1800")
        XCTAssertFalse(reopened.staticTexts["goal.red"].exists)
        reopened.buttons["settings.cancel"].tap()
        XCTAssertEqual(reopened.staticTexts["day.known"].label, "—")
    }

    func testDefaultGoalAndManualInclusion() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["goal.open"].tap()
        let target = app.textFields["goal.default"]
        target.tap()
        target.typeText("2000")
        app.buttons["settings.save"].tap()
        XCTAssertTrue(app.staticTexts["请填写正整数分级差值。"].waitForExistence(timeout: 3))
        let delta = app.textFields["goal.delta"]
        delta.tap()
        delta.typeText("600")
        app.buttons["settings.save"].tap()
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("2600")
        app.buttons["entry.quick"].tap()
        XCTAssertTrue(app.staticTexts["超出 600 kcal"].waitForExistence(timeout: 4))
        app.buttons["entry.done"].tap()
        XCTAssertTrue(app.staticTexts["! 特殊场景"].waitForExistence(timeout: 4))
        app.buttons["day.details"].tap()
        app.buttons["计入"].tap()
        app.buttons["settings.save"].tap()
        app.buttons["day.date"].tap()
        let cell = app.buttons["calendar.2026-12-18"]
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        XCTAssertTrue(cell.label.contains("特殊场景"))
        XCTAssertEqual(app.staticTexts["month.count"].label, "计入 1 天")
    }

    func testGoalPreviewAndCancel() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let open = app.buttons["goal.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let target = app.textFields["day.target"]
        target.tap()
        target.typeText("2000")
        app.buttons["settings.save"].tap()
        app.buttons["day.details"].tap()
        XCTAssertEqual(target.value as? String, "2000")
        app.buttons["settings.cancel"].tap()
        open.tap()
        let delta = app.textFields["goal.delta"]
        delta.tap()
        delta.typeText("600")
        app.buttons["收起键盘"].tap()
        let preview = app.staticTexts["goal.red"]
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        XCTAssertEqual(preview.label, "≥ 2600")
        app.buttons["settings.cancel"].tap()
        open.tap()
        XCTAssertTrue(delta.waitForExistence(timeout: 3))
        XCTAssertFalse(preview.exists)
    }
}
