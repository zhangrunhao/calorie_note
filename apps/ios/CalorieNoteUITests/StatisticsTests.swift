import XCTest

@MainActor
final class StatisticsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testExcludeFromPreviousWeek() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        defer { app.terminate() }
        add("1000", date: "2026-12-07", in: app)
        add("2000", date: "2026-12-09", in: app)
        openStats(app)
        waitForAmount("1,500", in: app.staticTexts["stats.mean"])
        XCTAssertEqual(app.otherElements["stats.count"].label, "计入 2 天")
        app.buttons["stats.point.2026-12-14"].tap()
        waitForAmount("—", in: app.staticTexts["stats.mean"])
        app.buttons["stats.point.2026-12-07"].tap()
        waitForAmount("1,500", in: app.staticTexts["stats.mean"])
        app.buttons["stats.detail"].tap()
        app.buttons["stats.expand.2026-12-09"].tap()
        XCTAssertTrue(app.staticTexts["未命名"].waitForExistence(timeout: 4))
        app.buttons["stats.mode.2026-12-09"].tap()
        app.buttons["排除"].tap()
        waitForAmount("1,000", in: app.staticTexts["stats.mean"])
        XCTAssertEqual(app.otherElements["stats.count"].label, "计入 1 天")
        XCTAssertTrue(app.staticTexts["未命名"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["food.save"].exists)
        capture("周明细")
        app.buttons["stats.back"].tap()
        waitForAmount("1,000", in: app.staticTexts["stats.mean"])
        capture("周折线图")
        app.buttons["stats.toggle"].tap()
        let previous = app.buttons["stats.row.2026-12-07"]
        XCTAssertTrue(previous.waitForExistence(timeout: 4))
        XCTAssertTrue(previous.label.contains("1,000"))
        app.buttons["stats.back"].tap()
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-09")
        XCTAssertEqual(app.staticTexts["day.known"].label, "2,000")
        app.terminate()
        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        openStats(reopened)
        waitForAmount("1,000", in: reopened.staticTexts["stats.mean"])
        reopened.buttons["stats.detail"].tap()
        XCTAssertEqual(reopened.buttons["stats.mode.2026-12-09"].label, "排除")
    }

    func testMonthPositionAndReverseChange() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        add("750", date: "2026-12-16", in: app)
        openStats(app)
        waitForAmount("750", in: app.staticTexts["stats.mean"])
        app.buttons["stats.toggle"].tap()
        app.buttons["月"].tap()
        app.buttons["stats.previous"].tap()
        let row = app.buttons["stats.row.2025-12-01"]
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        row.tap()
        XCTAssertTrue(app.staticTexts["月明细"].waitForExistence(timeout: 4))
        app.buttons["stats.back"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        app.buttons["stats.recent"].tap()
        app.buttons["日"].tap()
        let mode = app.buttons["stats.mode.2026-12-16"]
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        XCTAssertEqual(mode.label, "自动·计入")
        app.buttons["stats.back"].tap()
        app.buttons["day.details"].tap()
        app.buttons["排除"].tap()
        app.buttons["settings.save"].tap()
        openStats(app)
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        XCTAssertEqual(mode.label, "排除")
        app.buttons["stats.toggle"].tap()
        waitForAmount("750", in: app.staticTexts["stats.mean"])
        capture("日图空心点")
    }

    private func openStats(_ app: XCUIApplication) {
        let more = app.buttons["ledger.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 4))
        more.tap()
        app.buttons["热量统计"].tap()
    }

    private func add(_ kcal: String, date: String, in app: XCUIApplication) {
        app.buttons["day.date"].tap()
        app.buttons["calendar.\(date)"].tap()
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText(kcal)
        app.buttons["entry.quick"].tap()
        XCTAssertTrue(app.staticTexts["entry.notice"].waitForExistence(timeout: 4))
        app.buttons["entry.done"].tap()
    }

    private func waitForAmount(_ value: String, in element: XCUIElement) {
        let match = NSPredicate(format: "label == %@", value)
        let wait = XCTNSPredicateExpectation(predicate: match, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 5), .completed)
    }

    private func capture(_ title: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }
}
