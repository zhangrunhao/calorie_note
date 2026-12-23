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
        XCTAssertTrue(cell.label.contains("有备注") && cell.label.contains("无已知热量"))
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
