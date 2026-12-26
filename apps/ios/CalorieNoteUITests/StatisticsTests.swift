import XCTest

@MainActor
final class StatisticsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testCorrectionFromWeekAndExclusionChangesOnlyCalories() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.selectDay("2026-12-07", in: app)
        TestApp.addFood(in: app, name: "样本甲", kcal: "1000")
        TestApp.selectDay("2026-12-09", in: app)
        TestApp.addFood(in: app, name: "样本乙", kcal: "2000")
        TestApp.addFood(in: app, name: "白水", kcal: nil)
        weigh(in: app)
        TestApp.selectDay("2026-12-18", in: app)
        weigh(in: app)
        let weight = app.buttons["weight.open"]
        XCTAssertEqual(weight.value as? String, "65.2 kg，持平")
        openStats(app)
        openWeek("2026-12-07", mean: "1,500", weight: "65.2", in: app)
        app.buttons["calendar.cancel"].tap()
        app.buttons["stats.back"].tap()
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-18")
        openStats(app)
        openWeek("2026-12-07", mean: "1,500", weight: "65.2", in: app)
        returnToDay("2026-12-09", in: app)
        weight.tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText(XCUIKeyboardKey.delete.rawValue + "6")
        app.buttons["weight.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        openStats(app)
        openWeek("2026-12-07", mean: "1,500", weight: "65.6", in: app)
        returnToDay("2026-12-09", in: app)
        TestApp.openDaySettings(in: app)
        app.switches["day.exclude"].firstMatch.tap()
        app.buttons["settings.cancel"].tap()
        XCTAssertEqual(app.staticTexts["day.known"].label, "2,000")
        openStats(app)
        openWeek("2026-12-07", mean: "1,000", weight: "65.6", in: app)
        let excluded = app.buttons["calendar.2026-12-09"]
        XCTAssertTrue(excluded.waitForExistence(timeout: 4))
        XCTAssertEqual(excluded.label, "2026-12-09，所选周，2000 kcal")
        returnToDay("2026-12-18", in: app)
        XCTAssertEqual(weight.value as? String, "65.2 kg，下降 0.4 kg")
        weight.tap()
        XCTAssertEqual(app.staticTexts["weight.previous"].label, "上周均值 65.6 kg")
        XCTAssertEqual(app.staticTexts["weight.comparison"].label, "下降 0.4 kg")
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
        XCTAssertTrue(app.staticTexts["stats.range"].label.contains("11月30日"))
        XCTAssertFalse(app.buttons["stats.previous"].isEnabled || app.buttons["stats.next"].isEnabled)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stats.point.'")).count, 3)
        capture("双轴周趋势竖屏")
        openWeek("2026-12-14", mean: "—", weight: "65.2", in: app)
        app.buttons["calendar.cancel"].tap()
        openWeek("2026-12-07", mean: "—", weight: "—", in: app)
        app.buttons["calendar.cancel"].tap()
        openWeek("2026-11-30", mean: "750", weight: "—", in: app)
        TestApp.checkCalendarLegend(in: app)
        XCTAssertFalse(app.staticTexts["month.mean"].exists || app.staticTexts["month.count"].exists)
        let neighbor = app.buttons["calendar.2026-12-02"]
        XCTAssertTrue(neighbor.isSelected)
        XCTAssertEqual(neighbor.label, "2026-12-02，所选周，750 kcal")
        capture("跨月周月历摘要与三色图例")
        returnToDay("2026-12-02", in: app)
        TestApp.addFood(in: app, name: "补记", kcal: "250")
        openStats(app)
        openWeek("2026-11-30", mean: "1,000", weight: "—", in: app)
    }

    func testLargeTextYearWithNoEligibleSamples() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        TestApp.addFood(in: app, name: "今天不计入", kcal: "600")
        app.buttons["day.date"].tap()
        for _ in 0..<12 { app.buttons["month.previous"].tap() }
        app.buttons["calendar.2025-12-31"].tap()
        TestApp.addFood(in: app, name: "待补热量", kcal: nil)
        app.terminate()

        let large = TestApp.launch(id: id, largeText: true)
        defer { large.terminate() }
        openStats(large)
        XCTAssertEqual(large.staticTexts["stats.empty"].label, "暂无可统计数据")
        large.buttons["stats.year"].tap()
        let plot = large.descendants(matching: .any)["stats.plot"]
        XCTAssertTrue(plot.waitForExistence(timeout: 4))
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(large.staticTexts["stats.empty"].exists)
        capture("年图空页大字号")
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.003, dy: 0.5)).tap()
        let summary = large.buttons["stats.summary"]
        XCTAssertTrue(summary.label.contains("2025-12-29 至 2026-01-04"))
        XCTAssertTrue(summary.isHittable && summary.label.contains("计入 0 天"))
        capture("跨年摘要大字号")
    }

    func testSwipeRotationAndCrossYearHistory() {
        let app = TestApp.launch(id: UUID())
        defer {
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        weigh(in: app)
        TestApp.selectDay("2026-12-01", in: app)
        TestApp.addFood(in: app, name: "跨月", kcal: "1800")
        weigh(in: app, value: "65.8")
        TestApp.selectDay("2026-12-07", in: app)
        TestApp.addFood(in: app, name: "上周", kcal: "1550")
        weigh(in: app, value: "65.1")
        app.buttons["day.date"].tap()
        for _ in 0..<12 { app.buttons["month.previous"].tap() }
        app.buttons["calendar.2025-12-15"].tap()
        TestApp.addFood(in: app, name: "首周", kcal: "700")
        TestApp.selectDay("2025-12-31", in: app)
        TestApp.addFood(in: app, name: "跨年样本", kcal: "900")
        openStats(app)
        let range = app.staticTexts["stats.range"]
        let initial = range.label
        app.buttons["stats.point.2026-11-16"].swipeRight()
        waitForMove(from: initial, in: range)
        XCTAssertFalse(app.buttons["calendar.cancel"].exists)
        let pinned = range.label
        rotate(.landscapeLeft, in: app)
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
        rotate(.portrait, in: app)
        checkYear(in: app)
    }

    private func checkYear(in app: XCUIApplication) {
        app.buttons["stats.year"].tap()
        let plot = app.descendants(matching: .any)["stats.plot"]
        XCTAssertTrue(plot.waitForExistence(timeout: 5))
        let range = app.staticTexts["stats.range"]
        let initial = range.label
        XCTAssertEqual(initial, "2025-12-22 至 2026-12-20")
        let summary = app.buttons["stats.summary"]
        XCTAssertTrue(app.buttons["stats.year"].isSelected)
        XCTAssertFalse(app.sliders["stats.history"].exists || app.buttons["stats.all"].exists)
        XCTAssertFalse(app.staticTexts["stats.visible"].exists || app.buttons["stats.next"].isEnabled)
        let first = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.002, dy: 0.5))
        first.tap()
        XCTAssertTrue(summary.label.contains("12月22日"))
        first.press(forDuration: 0.1, thenDragTo: plot.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.5)))
        XCTAssertTrue(summary.label.contains("9月21日") && summary.label.contains("称重 0 天"))
        XCTAssertEqual(range.label, initial)
        XCTAssertFalse(app.buttons["calendar.cancel"].exists)
        capture("年图选中空周")
        let selected = summary.label
        rotate(.landscapeLeft, in: app)
        XCTAssertEqual(summary.label, selected)
        XCTAssertEqual(range.label, initial)
        XCTAssertTrue(summary.isHittable)
        capture("年图横屏")
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.998, dy: 0.5)).tap()
        XCTAssertTrue(summary.label.contains("65.2 kg") && summary.label.contains("称重 1 天"))
        rotate(.portrait, in: app)
        app.buttons["stats.previous"].tap()
        waitForMove(from: initial, in: range)
        let earliest = range.label
        XCTAssertTrue(earliest.contains("12月15日") && earliest.contains("12月21日"))
        XCTAssertTrue(summary.label.contains("700 kcal"))
        XCTAssertFalse(app.buttons["stats.previous"].isEnabled)
        capture("年图单周")
        app.buttons["stats.next"].tap()
        waitForMove(from: earliest, in: range)
        XCTAssertEqual(range.label, initial)
        checkCrossYearReturn(in: app, plot: plot)
    }

    private func checkCrossYearReturn(in app: XCUIApplication, plot: XCUIElement) {
        plot.coordinate(withNormalizedOffset: CGVector(dx: 1.5 / 52, dy: 0.5)).tap()
        let summary = app.buttons["stats.summary"]
        let selected = summary.label
        XCTAssertTrue(selected.contains("2025-12-29 至 2026-01-04"))
        XCTAssertTrue(selected.contains("900 kcal") && selected.contains("计入 1 天"))
        XCTAssertFalse(app.buttons["calendar.cancel"].exists)
        summary.tap()
        let january = app.buttons["calendar.2026-01-01"]
        XCTAssertTrue(january.waitForExistence(timeout: 4) && january.isSelected)
        XCTAssertEqual(app.staticTexts["stats.mean"].label, "900")
        capture("年图打开跨年周月历")
        app.buttons["calendar.cancel"].tap()
        XCTAssertTrue(january.waitForNonExistence(timeout: 4))
        XCTAssertEqual(summary.label, selected)
        summary.tap()
        returnToDay("2026-01-01", in: app)
    }
}

extension StatisticsTests {
    private func rotate(_ orientation: UIDeviceOrientation, in app: XCUIApplication) {
        XCUIDevice.shared.orientation = orientation
        let horizontal = orientation.isLandscape
        let ready = NSPredicate { _, _ in
            MainActor.assumeIsolated {
                let frame = app.frame
                return (frame.width > frame.height) == horizontal && app.staticTexts["stats.range"].exists
            }
        }
        let layout = XCTNSPredicateExpectation(predicate: ready, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [layout], timeout: 5), .completed)
    }

    private func returnToDay(_ iso: String, in app: XCUIApplication) {
        let date = app.buttons["calendar.\(iso)"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        date.tap()
        XCTAssertTrue(app.buttons["day.date"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["day.date"].value as? String, iso)
        XCTAssertFalse(app.buttons["stats.back"].exists)
    }

    private func waitForMove(from original: String, in range: XCUIElement) {
        let changed = NSPredicate(format: "exists == true AND label != %@", original)
        let expectation = XCTNSPredicateExpectation(predicate: changed, object: range)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func weigh(in app: XCUIApplication, value: String = "65.2") {
        app.buttons["weight.open"].tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText(value)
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
