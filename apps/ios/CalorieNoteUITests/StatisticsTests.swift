import XCTest

@MainActor
final class StatisticsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testExclusionChangesOnlyCalories() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.selectDay("2026-12-07", in: app)
        TestApp.addFood(in: app, name: "样本甲", kcal: "1000")
        TestApp.selectDay("2026-12-09", in: app)
        TestApp.addFood(in: app, name: "样本乙", kcal: "2000")
        weigh(in: app)
        openStats(app)
        openWeek("2026-12-07", mean: "1,500", weight: "65.2", in: app)
        app.buttons["calendar.cancel"].tap()
        app.buttons["stats.back"].tap()
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-09")
        TestApp.openDaySettings(in: app)
        app.switches["day.exclude"].firstMatch.tap()
        app.buttons["settings.cancel"].tap()
        XCTAssertEqual(app.staticTexts["day.known"].label, "2,000")
        openStats(app)
        openWeek("2026-12-07", mean: "1,000", weight: "65.2", in: app)
    }

    func testSingleMetricWeeksAndCrossMonthReturn() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.selectDay("2026-12-02", in: app)
        TestApp.addFood(in: app, name: "跨月样本", kcal: "750")
        TestApp.selectDay("2026-12-18", in: app)
        weigh(in: app)
        openStats(app)
        XCTAssertTrue(app.buttons["stats.recent"].isSelected)
        capture("双轴周趋势竖屏")
        openWeek("2026-12-14", mean: "—", weight: "65.2", in: app)
        app.buttons["calendar.cancel"].tap()
        XCTAssertTrue(app.buttons["stats.point.2026-11-30"].waitForExistence(timeout: 4))
        app.buttons["stats.all"].tap()
        openWeek("2026-11-30", mean: "750", weight: "—", in: app)
        let date = app.buttons["calendar.2026-12-02"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        date.tap()
        XCTAssertTrue(app.buttons["day.date"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-02")
        XCTAssertFalse(app.buttons["stats.back"].exists)
        TestApp.addFood(in: app, name: "补记", kcal: "250")
        openStats(app)
        openWeek("2026-11-30", mean: "1,000", weight: "—", in: app)
    }

    func testSwipeRotationAndCrossYearHistory() {
        let app = TestApp.launch(id: UUID())
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        weigh(in: app)
        app.buttons["day.date"].tap()
        for _ in 0..<12 { app.buttons["month.previous"].tap() }
        app.buttons["calendar.2025-12-31"].tap()
        TestApp.addFood(in: app, name: "跨年样本", kcal: "900")
        openStats(app)
        let range = app.staticTexts["stats.range"]
        let initial = range.label
        app.buttons["stats.point.2026-11-16"].swipeRight()
        waitForMove(from: initial, in: range)
        XCTAssertFalse(app.buttons["calendar.cancel"].exists)
        let pinned = range.label
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["stats.summary"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(range.label, pinned)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)).press(forDuration: 0.05, thenDragTo:
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.6)))
        waitForMove(from: pinned, in: range)
        XCTAssertFalse(app.buttons["calendar.cancel"].exists)
        app.buttons["stats.recent"].tap()
        let current = app.buttons["stats.point.2026-12-14"]
        XCTAssertTrue(current.waitForExistence(timeout: 4))
        capture("双轴周趋势横屏")
        openWeek("2026-12-14", mean: "—", weight: "65.2", in: app)
        app.buttons["calendar.cancel"].tap()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["stats.summary"].waitForExistence(timeout: 4))
        let all = app.buttons["stats.all"]
        all.tap()
        XCTAssertTrue(all.isSelected)
        let slider = app.sliders["stats.history"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0)
        openWeek("2025-12-29", mean: "900", weight: "—", in: app)
        XCTAssertTrue(app.buttons["calendar.2026-01-01"].waitForExistence(timeout: 4))
        app.buttons["calendar.cancel"].tap()
        XCTAssertTrue(app.buttons["stats.point.2025-12-29"].waitForExistence(timeout: 4))
    }

    private func waitForMove(from original: String, in range: XCUIElement) {
        let changed = NSPredicate(format: "exists == true AND label != %@", original)
        let expectation = XCTNSPredicateExpectation(predicate: changed, object: range)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func weigh(in app: XCUIApplication) {
        app.buttons["weight.open"].tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("65.2")
        app.buttons["weight.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    }

    private func openStats(_ app: XCUIApplication) {
        let more = app.buttons["ledger.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 4))
        more.tap()
        app.buttons["热量统计"].tap()
        XCTAssertTrue(app.staticTexts["stats.range"].waitForExistence(timeout: 5))
        for id in ["stats.toggle", "stats.detail", "review.preview", "review.save"] {
            XCTAssertFalse(app.buttons[id].exists)
        }
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS '导出'")).firstMatch.exists)
    }

    private func openWeek(_ iso: String, mean: String, weight: String, in app: XCUIApplication) {
        let point = app.buttons["stats.point.\(iso)"]
        XCTAssertTrue(point.waitForExistence(timeout: 4))
        point.tap()
        XCTAssertTrue(app.staticTexts["stats.mean"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["stats.mean"].label, mean)
        XCTAssertEqual(app.staticTexts["stats.weight"].label, weight)
    }

    private func capture(_ title: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }
}
