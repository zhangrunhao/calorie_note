import XCTest

@MainActor
final class DailyMetricsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testHiddenSleepPersistsWithoutLosingTheWakeDay() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        let sleep = app.buttons["sleep.open"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 4))
        sleep.tap()
        app.buttons["sleep.4"].tap()
        XCTAssertTrue(app.buttons["sleep.4"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(sleep.value as? String, "好")
        let right = sleep.frame.maxX
        toggleSleep(in: app, wasOn: true)
        XCTAssertFalse(sleep.exists)
        let weight = app.buttons["weight.open"]
        XCTAssertEqual(weight.frame.maxX, right, accuracy: 1)
        capture("隐藏睡眠-体重独占整行")
        weight.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(app.textFields["weight.kg"].waitForExistence(timeout: 4))
        app.buttons["weight.cancel"].tap()
        TestApp.selectStyle("arc", in: app)
        TestApp.selectDay("2026-12-17", in: app)
        XCTAssertFalse(sleep.exists)
        app.terminate()

        let reopened = TestApp.launch(id: id)
        XCTAssertTrue(reopened.buttons["weight.open"].waitForExistence(timeout: 4))
        XCTAssertFalse(reopened.buttons["sleep.open"].exists)
        capture("隐藏睡眠-半弧重启")
        toggleSleep(in: reopened, wasOn: false, style: "半弧刻度")
        XCTAssertEqual(reopened.buttons["sleep.open"].value as? String, "好")
        TestApp.selectDay("2026-12-17", in: reopened)
        XCTAssertEqual(reopened.buttons["sleep.open"].value as? String, "未记录")
        toggleSleep(in: reopened, wasOn: true, style: "半弧刻度")
        reopened.terminate()

        let isolated = TestApp.launch(id: UUID())
        defer { isolated.terminate() }
        XCTAssertTrue(isolated.buttons["sleep.open"].waitForExistence(timeout: 4))
        XCTAssertEqual(isolated.buttons["sleep.open"].value as? String, "未记录")
    }

    func testCompactMetricActionsAndComparisonsInBothStyles() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let weight = app.buttons["weight.open"]
        let sleep = app.buttons["sleep.open"]
        XCTAssertTrue(weight.waitForExistence(timeout: 4))
        XCTAssertEqual(weight.value as? String, "点击记录")
        XCTAssertEqual(sleep.value as? String, "未记录")
        capture("体重睡眠未记录")
        TestApp.selectDay("2026-12-09", in: app)
        saveWeight("63.6", in: app)
        XCTAssertEqual(weight.value as? String, "63.6 kg")
        capture("体重无上周基准")

        for (style, day, input, expected) in [
            ("ring", "2026-12-17", "63.6", "63.6 kg，持平"),
            ("arc", "2026-12-18", "63.95", "63.95 kg，上升 0.35 kg")
        ] {
            if style == "arc" { TestApp.selectStyle(style, in: app) }
            TestApp.selectDay(day, in: app)
            saveWeight(input, in: app)
            XCTAssertEqual(weight.value as? String, expected)
            sleep.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            let choice = app.buttons["sleep.5"]
            XCTAssertTrue(choice.waitForExistence(timeout: 4))
            choice.tap()
            XCTAssertTrue(choice.waitForNonExistence(timeout: 4))
            XCTAssertEqual(sleep.value as? String, "极好")
            checkCompactTargets(weight, sleep)
            capture("体重睡眠-" + expected + "-" + style)
        }
    }

    func testCompactRowAndLargeReadings() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        TestApp.selectDay("2026-12-09", in: app)
        saveWeight("63.6", in: app)
        TestApp.selectDay("2026-12-18", in: app)
        saveWeight("63.25", in: app)
        TestApp.setGoal(in: app, target: "2200")
        TestApp.addFood(in: app, name: "示例餐", kcal: "1560")
        let weight = app.buttons["weight.open"]
        let sleep = app.buttons["sleep.open"]
        sleep.tap()
        app.buttons["sleep.4"].tap()
        XCTAssertTrue(app.buttons["sleep.4"].waitForNonExistence(timeout: 4))
        for style in ["ring", "arc"] {
            if style == "arc" { TestApp.selectStyle(style, in: app) }
            XCTAssertEqual(weight.value as? String, "63.25 kg，下降 0.35 kg")
            XCTAssertEqual(sleep.value as? String, "好")
            checkCompactTargets(weight, sleep)
            capture("单行体重与睡眠-" + style)
        }
        TestApp.selectDay("2026-12-17", in: app)
        saveWeight("9223372036854775.8", in: app)
        XCTAssertLessThanOrEqual(weight.frame.maxY, sleep.frame.minY)
        capture("长体重与差值")
        app.terminate()

        let large = TestApp.launch(id: id, largeText: true)
        defer { large.terminate() }
        TestApp.selectDay("2026-12-17", in: large)
        let expanded = large.buttons["weight.open"]
        XCTAssertTrue(expanded.waitForExistence(timeout: 4))
        XCTAssertTrue((expanded.value as? String ?? "").contains("9223372036854775.8 kg"))
        XCTAssertLessThanOrEqual(expanded.frame.maxX, large.frame.maxX)
        XCTAssertFalse(expanded.frame.intersects(large.buttons["sleep.open"].frame))
        capture("大字号长体重与差值")
    }

    private func checkCompactTargets(_ weight: XCUIElement, _ sleep: XCUIElement) {
        XCTAssertEqual(weight.frame.midY, sleep.frame.midY, accuracy: 1)
        XCTAssertEqual(weight.frame.height, sleep.frame.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(min(weight.frame.height, sleep.frame.height), 48)
        XCTAssertLessThanOrEqual(weight.frame.maxX, sleep.frame.minX)
    }

    private func saveWeight(_ value: String, in app: XCUIApplication) {
        app.buttons["weight.open"].tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText(value)
        app.buttons["weight.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
    }

    private func toggleSleep(in app: XCUIApplication, wasOn: Bool, style: String = "餐盘圆环") {
        TestApp.openSettings(in: app)
        let toggle = app.switches["sleep.show"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        XCTAssertEqual(toggle.value as? String, wasOn ? "1" : "0")
        XCTAssertGreaterThanOrEqual(toggle.frame.minY, app.buttons["style.open"].frame.maxY)
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, wasOn ? "0" : "1")
        XCTAssertEqual(app.buttons["style.open"].value as? String, style)
        TestApp.returnHome(in: app)
    }

    private func capture(_ title: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }
}
