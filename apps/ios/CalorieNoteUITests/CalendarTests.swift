import XCTest

@MainActor
final class CalendarTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testMonthAndNote() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        XCTAssertFalse(app.buttons["day.previous"].exists || app.buttons["day.next"].exists)
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.openNote(in: app)
        let note = app.textViews["detail.note"]
        note.tap()
        note.typeText("Only note")
        app.buttons["note.save"].tap()
        let date = app.buttons["day.date"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        date.tap()
        let cell = app.buttons["calendar.2026-12-17"]
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        XCTAssertEqual(cell.label, "2026-12-17，无已知热量，有备注")
        XCTAssertTrue(cell.isSelected)
        XCTAssertEqual(app.buttons["calendar.2026-12-18"].label, "2026-12-18，今天，无已知热量")
        TestApp.checkCalendarLegend(in: app)
        capture("普通月历仅备注与三色图例")
        app.buttons["month.next"].tap()
        XCTAssertTrue(app.buttons["calendar.2027-01-31"].waitForExistence(timeout: 4))
        app.buttons["calendar.cancel"].tap()
        XCTAssertEqual(date.value as? String, "2026-12-17")
        date.tap()
        app.buttons["calendar.today"].tap()
        XCTAssertEqual(date.value as? String, "2026-12-18")
        date.tap()
        cell.tap()
        XCTAssertTrue(date.label.contains("昨天") && date.label.contains("12月17日"))
        let more = app.buttons["ledger.more"]
        XCTAssertNotEqual(more.value as? String, "有当天备注")
        more.tap()
        let menuNote = app.buttons["day.note"]
        XCTAssertTrue(menuNote.waitForExistence(timeout: 4))
        XCTAssertEqual(menuNote.label, "查看备注")
        menuNote.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        note.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Only note".count))
        app.buttons["note.save"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 4))
        date.tap()
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        XCTAssertFalse(cell.label.contains("有备注"))
        app.buttons["calendar.cancel"].tap()
        more.tap()
        XCTAssertTrue(menuNote.waitForExistence(timeout: 4))
        XCTAssertEqual(menuNote.label, "写备注")
    }

    func testNameOnlyAndMixedDaysWithGoal() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setGoal(in: app, target: "2200")
        TestApp.addFood(in: app, name: "清茶", kcal: nil)
        TestApp.selectDay("2026-12-19", in: app)
        TestApp.addFood(in: app, name: "餐点", kcal: "2201")
        TestApp.addFood(in: app, name: "白水", kcal: nil)
        app.buttons["day.date"].tap()
        TestApp.checkCalendarLegend(in: app)
        XCTAssertEqual(app.buttons["calendar.2026-12-18"].label, "2026-12-18，今天，0 kcal，减脂范围")
        XCTAssertEqual(app.buttons["calendar.2026-12-19"].label, "2026-12-19，2201 kcal，平稳体重")
        XCTAssertEqual(app.buttons["calendar.2026-12-20"].label, "2026-12-20，无已知热量")
        XCTAssertEqual(app.staticTexts["month.mean"].label, "—")
        XCTAssertEqual(app.staticTexts["month.count"].label, "计入 0 天")
        capture("普通月历仅名称与混合记录")
    }

    func testLargeTextLegend() {
        let app = TestApp.launch(id: UUID(), largeText: true)
        defer { app.terminate() }
        app.buttons["day.date"].tap()
        XCTAssertTrue(app.buttons["calendar.2026-12-18"].waitForExistence(timeout: 4))
        app.swipeUp()
        TestApp.checkCalendarLegend(in: app)
        capture("普通月历大字号图例")
    }

    private func capture(_ title: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }

    func testAdjacentDatesAreSelectableWithoutChangingMonthTotals() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.selectDay("2026-11-30", in: app)
        TestApp.addFood(in: app, name: "米饭", kcal: "120")
        TestApp.selectDay("2026-12-02", in: app)
        app.buttons["day.date"].tap()
        let neighbor = app.buttons["calendar.2026-11-30"]
        XCTAssertTrue(neighbor.waitForExistence(timeout: 4))
        XCTAssertTrue(neighbor.label.contains("120 kcal"))
        XCTAssertEqual(app.staticTexts["month.count"].label, "计入 0 天")
        app.buttons["calendar.2027-01-03"].tap()
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2027-01-03")
    }

    func testChangeDayOnlyWhenEditingSavedEntry() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let date = app.buttons["day.date"]
        date.tap()
        app.buttons["calendar.2026-12-19"].tap()
        TestApp.addFood(in: app, name: "米饭 半碗", kcal: "120")
        XCTAssertEqual(date.value as? String, "2026-12-19")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch.tap()
        XCTAssertFalse(app.buttons["draft.previous"].exists || app.buttons["draft.next"].exists)
        let draftDate = app.buttons["draft.date"]
        XCTAssertFalse(draftDate.exists)
        app.buttons["food.more"].tap()
        draftDate.tap()
        TestApp.checkCalendarLegend(in: app)
        XCTAssertEqual(app.staticTexts["month.mean"].label, "—")
        XCTAssertEqual(app.staticTexts["month.count"].label, "计入 0 天")
        app.buttons["calendar.2026-12-17"].tap()
        XCTAssertEqual(app.textFields["food.name"].value as? String, "米饭 半碗")
        XCTAssertEqual(app.textFields["food.kcal"].value as? String, "120")
        XCTAssertEqual(draftDate.value as? String, "2026-12-17")
        app.buttons["food.save"].tap()
        XCTAssertEqual(date.value as? String, "2026-12-17")
        date.tap()
        let cell = app.buttons["calendar.2026-12-17"]
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        XCTAssertTrue(cell.label.contains("120 kcal"))
        XCTAssertEqual(app.staticTexts["month.count"].label, "计入 1 天")
    }
}

extension TestApp {
    static func checkCalendarLegend(in app: XCUIApplication) {
        for label in ["✓ 减脂范围", "↑ 平稳体重", "! 热量超标"] {
            XCTAssertTrue(app.staticTexts[label].waitForExistence(timeout: 4), label)
        }
        for text in ["有备注", "未填热量", "达标", "轻微偏航", "特殊场景"] {
            let matches = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
            XCTAssertFalse(matches.firstMatch.exists, text)
        }
    }
}
