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
        app.buttons["day.previous"].tap()
        app.buttons["day.details"].tap()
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
        XCTAssertTrue(app.staticTexts["昨天"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["day.details"].value as? String, "有当天备注")
    }

    func testChangeDayWithDraft() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("米饭 半碗")
        let date = app.buttons["day.date"]
        XCTAssertTrue(date.waitForExistence(timeout: 3))
        date.tap()
        app.buttons["calendar.2026-12-19"].tap()
        XCTAssertEqual(search.value as? String, "米饭 半碗")
        app.buttons["food.new"].tap()
        app.textFields["food.kcal"].typeText("120")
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
