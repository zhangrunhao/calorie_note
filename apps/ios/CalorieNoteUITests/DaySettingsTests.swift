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
        XCTAssertFalse(app.buttons["goal.open"].exists || app.buttons["day.note"].exists)
        app.buttons["ledger.more"].tap()
        let items = ["写备注", "当日设置", "热量统计", "数据管理", "其他设置"].map { app.buttons[$0] }
        for item in items { XCTAssertTrue(item.waitForExistence(timeout: 3)) }
        for (first, second) in zip(items, items.dropFirst()) {
            XCTAssertLessThan(first.frame.minY, second.frame.minY)
        }
        XCTAssertFalse(app.buttons["每日详情"].exists)
        items[0].tap()
        XCTAssertTrue(app.textViews["detail.note"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.textFields["detail.workout"].exists || app.buttons["day.target"].exists)
        app.buttons["note.cancel"].tap()
        TestApp.openDaySettings(in: app)
        XCTAssertEqual(app.buttons["day.target"].value as? String, "未设置")
        XCTAssertFalse(app.buttons["settings.save"].exists || app.textViews["detail.note"].exists)
    }

    func testFutureGoalRefreshesTodayButNotPastGoal() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setGoal(in: app, target: "1800")
        TestApp.selectDay("2026-12-19", in: app)
        TestApp.openDaySettings(in: app)
        let target = app.buttons["day.target"]
        XCTAssertEqual(target.value as? String, "1,800 kcal")
        target.tap()
        TestApp.replaceGoalInput(in: app, with: "2000")
        app.buttons["goal.save"].tap()
        XCTAssertTrue(app.textFields["goal.default"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(target.waitForExistence(timeout: 4))
        XCTAssertEqual(target.value as? String, "2,000 kcal")
        app.buttons["settings.cancel"].tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["day.limit"].exists || app.staticTexts["目标 2,000 kcal"].exists)
        TestApp.selectDay("2026-12-18", in: app)
        checkTodayTarget("2,000 kcal", in: app)
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.openDaySettings(in: app)
        XCTAssertFalse(target.exists || app.buttons["当日目标"].exists)
        let history = app.descendants(matching: .any)["day.target"].firstMatch
        XCTAssertEqual(history.value as? String, "未设置")
        app.buttons["settings.cancel"].tap()
        TestApp.openSettings(in: app)
        XCTAssertEqual(app.buttons["goal.open"].value as? String, "2,000 kcal")
        XCTAssertFalse(app.staticTexts["preview.limit"].exists)
        TestApp.returnHome(in: app)
        TestApp.setGoal(in: app, target: "2100")
        XCTAssertTrue(app.staticTexts["未设热量目标"].exists)
        TestApp.selectDay("2026-12-18", in: app)
        checkTodayTarget("2,100 kcal", in: app)
    }

    private func checkTodayTarget(_ expected: String, in app: XCUIApplication) {
        XCTAssertFalse(app.staticTexts["day.limit"].exists || app.staticTexts["目标 " + expected].exists)
        TestApp.openDaySettings(in: app)
        let target = app.buttons["day.target"]
        XCTAssertEqual(target.value as? String, expected)
        app.buttons["settings.cancel"].tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 4))
    }

    func testNoteSaveAndDiscard() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        TestApp.openNote(in: app)
        let note = app.textViews["detail.note"]
        note.tap()
        note.typeText("测试备注")
        app.buttons["note.save"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["测试备注"].exists)
        app.buttons["ledger.more"].tap()
        app.buttons["查看备注"].tap()
        XCTAssertEqual(note.value as? String, "测试备注")
        note.tap()
        note.typeText("丢弃")
        app.buttons["note.cancel"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 4))
        app.terminate()

        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        TestApp.openNote(in: reopened)
        XCTAssertEqual(reopened.textViews["detail.note"].value as? String, "测试备注")
    }

    func testExclusionPersistsWithoutChangingGradeOrIntake() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        TestApp.setGoal(in: app, target: "2000")
        TestApp.addFood(in: app, name: "聚餐", kcal: "2600")
        TestApp.openDaySettings(in: app)
        toggleExclusion(in: app, from: "0", to: "1")
        XCTAssertEqual(app.staticTexts["day.balance"].label, "超出 600 kcal")
        XCTAssertEqual(app.staticTexts["day.balance"].value as? String, "热量超标")
        XCTAssertFalse(app.staticTexts["! 热量超标"].exists)
        app.terminate()

        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        TestApp.openDaySettings(in: reopened)
        toggleExclusion(in: reopened, from: "1", to: "0")
        reopened.buttons["day.date"].tap()
        let cell = reopened.buttons["calendar.2026-12-18"]
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        XCTAssertEqual(cell.label, "2026-12-18，今天，2600 kcal，热量超标")
        XCTAssertEqual(reopened.staticTexts["month.count"].label, "计入 0 天")
    }

    private func toggleExclusion(in app: XCUIApplication, from: String, to expected: String) {
        let toggle = app.switches["day.exclude"].firstMatch
        XCTAssertEqual(toggle.value as? String, from)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        XCTAssertEqual(toggle.value as? String, expected)
        app.buttons["settings.cancel"].tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 4))
    }

    func testGoalInputAndConfirmedCancellation() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.openGoals(in: app)
        let field = app.textFields["goal.default"]
        let save = app.buttons["goal.save"]
        let cancel = app.buttons["取消热量目标"]
        XCTAssertFalse(save.isEnabled || cancel.exists)
        XCTAssertFalse(app.textFields["goal.delta"].exists || app.staticTexts["goal.red"].exists)
        for input in ["0", "-1", "1.2", "9223372036854775808"] {
            TestApp.replaceGoalInput(in: app, with: input)
            XCTAssertFalse(save.isEnabled)
        }
        TestApp.replaceGoalInput(in: app, with: "2200")
        save.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        TestApp.returnHome(in: app)
        TestApp.addFood(in: app, name: "午餐", kcal: "2200")
        XCTAssertEqual(app.staticTexts["day.balance"].value as? String, "减脂范围")
        XCTAssertFalse(app.staticTexts["✓ 减脂范围"].exists)
        TestApp.openGoals(in: app)
        TestApp.replaceGoalInput(in: app, with: "")
        XCTAssertFalse(save.isEnabled)
        XCTAssertEqual(save.label, "保存")
        cancel.tap()
        XCTAssertTrue(app.staticTexts["确认取消热量目标？"].exists)
        XCTAssertTrue(app.staticTexts["从今天起生效，不影响历史记录。"].exists)
        app.buttons["保留目标"].tap()
        app.buttons["goal.cancel"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["goal.open"].value as? String, "2,200 kcal")
        app.buttons["goal.open"].tap()
        XCTAssertEqual(field.value as? String, "2200")
        cancel.tap()
        app.buttons["确认取消"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["goal.open"].value as? String, "未设置")
        TestApp.returnHome(in: app)
        XCTAssertEqual(app.staticTexts["day.known"].label, "2,200")
        XCTAssertFalse(app.staticTexts["day.balance"].exists || app.staticTexts["✓ 减脂范围"].exists)
    }

    func testSwipeDismissDiscardsGoalDraft() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.openGoals(in: app)
        TestApp.replaceGoalInput(in: app, with: "2000")
        app.buttons["收起键盘"].tap()
        TestApp.dragSheetDown(in: app, closeID: "goal.cancel")
        XCTAssertTrue(app.textFields["goal.default"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["goal.open"].value as? String, "未设置")
    }
}
