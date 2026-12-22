import XCTest

@MainActor
final class DaySettingsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testMoreMenuTargets() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["ledger.more"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["goal.open"].exists)
        XCTAssertFalse(app.buttons["day.details"].exists)
        app.buttons["ledger.more"].tap()
        let items = ["每日详情", "热量统计", "数据管理", "其他设置"].map { app.buttons[$0] }
        for item in items { XCTAssertTrue(item.waitForExistence(timeout: 3)) }
        for (first, second) in zip(items, items.dropFirst()) {
            XCTAssertLessThan(first.frame.minY, second.frame.minY)
        }
        items[0].tap()
        XCTAssertTrue(app.textFields["day.target"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.textFields["goal.default"].exists)
        app.buttons["settings.cancel"].tap()
        TestApp.openGoals(in: app)
        XCTAssertFalse(app.textFields["day.target"].exists)
        XCTAssertTrue(app.textFields["goal.delta"].exists)
        app.buttons["settings.cancel"].tap()
        TestApp.returnHome(in: app)
    }

    func testSelectedDayPreview() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setDefaultGoal(in: app, target: "1800", delta: "400")
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.openDetails(in: app)
        let single = app.textFields["day.target"]
        single.tap()
        single.typeText("1600")
        app.buttons["settings.save"].tap()
        TestApp.openSettings(in: app)
        let goal = app.buttons["goal.open"]
        let preview = app.staticTexts["preview.limit"]
        XCTAssertEqual(goal.value as? String, "1,800 kcal")
        XCTAssertEqual(preview.label, "目标 1,600 kcal")
        for save in [true, false] {
            goal.tap()
            let field = app.textFields["goal.default"]
            field.tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + (save ? "2000" : "3000"))
            app.buttons[save ? "settings.save" : "settings.cancel"].tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 4))
            XCTAssertTrue(preview.waitForExistence(timeout: 4))
            XCTAssertEqual(goal.value as? String, "2,000 kcal")
            XCTAssertEqual(preview.label, "目标 1,600 kcal")
        }
        TestApp.returnHome(in: app)
        XCTAssertEqual(app.staticTexts["day.limit"].label, "目标 1,600 kcal")
        TestApp.selectDay("2026-12-18", in: app)
        XCTAssertEqual(app.staticTexts["day.limit"].label, "目标 2,000 kcal")
    }

    func testNoteAndSingleTarget() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        TestApp.openDetails(in: app)
        let note = app.descendants(matching: .any)["detail.note"].firstMatch
        note.tap()
        note.typeText("测试备注")
        app.buttons["收起键盘"].tap()
        let single = app.textFields["day.target"]
        single.tap()
        single.typeText("1800")
        app.buttons["settings.save"].tap()
        let more = app.buttons["ledger.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 4))
        XCTAssertEqual(more.value as? String, "有当天备注")
        XCTAssertFalse(app.staticTexts["测试备注"].exists)
        app.terminate()

        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        TestApp.openDetails(in: reopened)
        XCTAssertEqual(reopened.textFields["day.target"].value as? String, "1800")
        reopened.buttons["settings.cancel"].tap()
        TestApp.openGoals(in: reopened)
        XCTAssertFalse(reopened.staticTexts["goal.red"].exists)
        reopened.buttons["settings.cancel"].tap()
        TestApp.returnHome(in: reopened)
        XCTAssertEqual(reopened.staticTexts["day.known"].label, "—")
    }

    func testDefaultGoalAndManualInclusion() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.openGoals(in: app)
        let target = app.textFields["goal.default"]
        target.tap()
        target.typeText("2000")
        app.buttons["settings.save"].tap()
        XCTAssertTrue(app.staticTexts["请填写正整数分级差值。"].waitForExistence(timeout: 3))
        let delta = app.textFields["goal.delta"]
        delta.tap()
        delta.typeText("600")
        app.buttons["settings.save"].tap()
        TestApp.returnHome(in: app)
        TestApp.addFood(in: app, name: "聚餐", kcal: "2600")
        XCTAssertEqual(app.staticTexts["day.balance"].label, "超出 600 kcal")
        XCTAssertTrue(app.staticTexts["! 特殊场景"].waitForExistence(timeout: 4))
        TestApp.openDetails(in: app)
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
        TestApp.openDetails(in: app)
        let target = app.textFields["day.target"]
        target.tap()
        target.typeText("2000")
        app.buttons["settings.save"].tap()
        TestApp.openGoals(in: app)
        let delta = app.textFields["goal.delta"]
        delta.tap()
        delta.typeText("600")
        app.buttons["收起键盘"].tap()
        let preview = app.staticTexts["goal.red"]
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        XCTAssertEqual(preview.label, "≥ 2600")
        app.buttons["settings.cancel"].tap()
        TestApp.returnHome(in: app)
        TestApp.openGoals(in: app)
        XCTAssertFalse(preview.exists)
        app.buttons["settings.cancel"].tap()
        TestApp.returnHome(in: app)
        TestApp.openDetails(in: app)
        XCTAssertEqual(target.value as? String, "2000")
    }
}
