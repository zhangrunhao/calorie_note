import XCTest

@MainActor
final class HomeFeedbackTests: XCTestCase {
    func testMoveOnlyPositiveMealAndReopen() {
        continueAfterFailure = false
        let run = UUID()
        let app = TestApp.launch(id: run)
        TestApp.setGoal(in: app, target: "2200")
        let balance = app.staticTexts["day.balance"]
        XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].waitForExistence(timeout: 4))
        XCTAssertEqual(balance.label, "剩余 2,200 kcal")
        TestApp.addFood(in: app, name: "只记名称", kcal: nil)
        XCTAssertTrue(app.staticTexts["1 笔"].waitForExistence(timeout: 4))
        XCTAssertEqual(balance.value as? String, "减脂范围")
        TestApp.addFood(in: app, name: "样本餐", kcal: "800")
        TestApp.waitForAmount("800", in: app.staticTexts["day.known"])
        XCTAssertEqual(balance.label, "剩余 1,400 kcal")
        TestApp.selectStyle("arc", in: app)
        XCTAssertEqual(balance.label, "剩余 1,400 kcal")
        checkMonth(in: app, today: "800", yesterday: nil)
        moveMealToYesterday(in: app)
        checkMonth(in: app, today: "0", yesterday: "800")
        app.terminate()

        let reopened = TestApp.launch(id: run)
        defer { reopened.terminate() }
        XCTAssertTrue(reopened.staticTexts["1 笔"].waitForExistence(timeout: 4))
        XCTAssertEqual(reopened.staticTexts["day.known"].label, "0")
        XCTAssertEqual(reopened.staticTexts["day.balance"].label, "剩余 2,200 kcal")
        TestApp.selectDay("2026-12-17", in: reopened)
        TestApp.waitForAmount("800", in: reopened.staticTexts["day.known"])
        reopened.buttons.matching(NSPredicate(format: "label BEGINSWITH '样本餐'")).firstMatch.tap()
        reopened.buttons["food.delete"].tap()
        reopened.alerts.firstMatch.buttons.matching(identifier: "delete.confirm").firstMatch.tap()
        XCTAssertTrue(reopened.staticTexts["这天还没有饮食记录"].waitForExistence(timeout: 4))
        XCTAssertEqual(reopened.staticTexts["day.known"].label, "0")
        checkMonth(in: reopened, today: "0", yesterday: nil)
    }

    private func moveMealToYesterday(in app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '样本餐'")).firstMatch.tap()
        app.buttons["food.more"].tap()
        TestApp.selectDay("2026-12-17", in: app, context: "draft")
        app.buttons["food.save"].tap()
        XCTAssertTrue(app.textFields["food.name"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-17")
        XCTAssertTrue(app.staticTexts["未设热量目标"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["day.balance"].exists)
    }

    private func checkMonth(in app: XCUIApplication, today: String, yesterday: String?) {
        app.buttons["day.date"].tap()
        let current = app.buttons["calendar.2026-12-18"]
        let previous = app.buttons["calendar.2026-12-17"]
        XCTAssertTrue(current.waitForExistence(timeout: 4))
        XCTAssertTrue(current.label.contains("\(today) kcal，减脂范围"))
        XCTAssertTrue(previous.label.contains(yesterday.map { "\($0) kcal" } ?? "无已知热量"))
        XCTAssertEqual(app.staticTexts["month.mean"].label, yesterday ?? "—")
        XCTAssertEqual(app.staticTexts["month.count"].label, yesterday == nil ? "计入 0 天" : "计入 1 天")
        app.buttons["calendar.cancel"].tap()
        XCTAssertTrue(current.waitForNonExistence(timeout: 4))
    }
}
