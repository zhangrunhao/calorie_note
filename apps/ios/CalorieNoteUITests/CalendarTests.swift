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
        TestApp.openDetails(in: app)
        let note = app.descendants(matching: .any)["detail.note"].firstMatch
        note.tap()
        note.typeText("Only note")
        app.buttons["settings.save"].tap()
        let date = app.buttons["day.date"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        date.tap()
        let cell = app.buttons["calendar.2026-12-17"]
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        XCTAssertTrue(cell.label.contains("有备注") && cell.label.contains("无已知热量"))
        app.buttons["month.next"].tap()
        XCTAssertTrue(app.buttons["calendar.2027-01-01"].waitForExistence(timeout: 4))
        app.buttons["calendar.cancel"].tap()
        XCTAssertEqual(date.value as? String, "2026-12-17")
        date.tap()
        app.buttons["calendar.today"].tap()
        XCTAssertEqual(date.value as? String, "2026-12-18")
        date.tap()
        cell.tap()
        XCTAssertTrue(date.label.contains("昨天") && date.label.contains("12月17日"))
        XCTAssertEqual(app.buttons["ledger.more"].value as? String, "有当天备注")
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
