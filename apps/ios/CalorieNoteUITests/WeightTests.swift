import XCTest

@MainActor
final class WeightTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func checkLockedDay(in app: XCUIApplication) {
        for id in ["weight.date", "calendar.today"] {
            XCTAssertFalse(app.buttons[id].exists)
        }
        // The home date can remain in the accessibility tree behind the half-height sheet.
        let panel = app.otherElements["weight.form"]
        XCTAssertTrue(panel.exists && panel.textFields["weight.kg"].exists)
        let dates = NSPredicate(format: "label CONTAINS '12月17日' OR label CONTAINS '2026-12-17'")
        XCTAssertFalse(panel.descendants(matching: .any).matching(dates).firstMatch.exists)
    }

    func testYesterdayWeightCreateCorrectThenCancel() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        let open = app.buttons["weight.open"]
        let sleep = app.buttons["sleep.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        XCTAssertEqual(open.label, "今日体重")
        XCTAssertEqual(open.value as? String, "点击记录")
        XCTAssertEqual(open.frame.midY, sleep.frame.midY, accuracy: 1)
        XCTAssertLessThanOrEqual(open.frame.maxX, sleep.frame.minX)
        XCTAssertGreaterThanOrEqual(open.frame.height, 44)
        XCTAssertGreaterThanOrEqual(sleep.frame.height, 44)
        TestApp.selectDay("2026-12-17", in: app)
        open.tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        checkLockedDay(in: app)
        XCTAssertFalse(app.buttons["晨重"].exists || app.buttons["晚重"].exists)
        field.typeText("65.2")
        XCTAssertFalse(app.staticTexts["weight.previous"].exists || app.staticTexts["weight.comparison"].exists)
        app.buttons["weight.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        for cancel in [false, true] {
            XCTAssertTrue(open.waitForExistence(timeout: 4))
            let expected = cancel ? "65.35" : "65.2"
            XCTAssertEqual(open.value as? String, "\(expected) kg")
            open.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            checkLockedDay(in: app)
            XCTAssertEqual(field.value as? String, expected)
            field.typeText(XCUIKeyboardKey.delete.rawValue + (cancel ? "6" : "35"))
            XCTAssertEqual(field.value as? String, cancel ? "65.36" : "65.35")
            app.buttons[cancel ? "weight.cancel" : "weight.save"].tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        }
        XCTAssertEqual(open.value as? String, "65.35 kg")
        TestApp.selectDay("2026-12-18", in: app)
        XCTAssertEqual(open.value as? String, "点击记录")
        app.terminate()
        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        TestApp.selectDay("2026-12-17", in: reopened)
        XCTAssertEqual(reopened.buttons["weight.open"].value as? String, "65.35 kg")
    }

    func testPreviousWeekPreviewAndCancel() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let open = app.buttons["weight.open"]
        let field = app.textFields["weight.kg"]
        let preview = app.staticTexts["weight.comparison"]
        let previous = app.staticTexts["weight.previous"]
        for (date, input) in [("2026-12-07", "63.55"), ("2026-12-13", "63.65")] {
            TestApp.selectDay(date, in: app)
            open.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            field.typeText(input)
            app.buttons["weight.save"].tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        }
        TestApp.selectDay("2026-12-17", in: app)
        XCTAssertEqual(open.value as? String, "点击记录")
        open.tap()
        XCTAssertTrue(previous.waitForExistence(timeout: 4))
        XCTAssertEqual(previous.label, "上周均值 63.6 kg")
        XCTAssertFalse(preview.exists)
        field.typeText("63.25")
        checkPreview(preview, "下降 0.35 kg")
        app.buttons["weight.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        XCTAssertEqual(open.value as? String, "63.25 kg，下降 0.35 kg")
        XCTAssertFalse(previous.exists)
        open.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        checkLockedDay(in: app)
        let removeFraction = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2)
        field.typeText(removeFraction)
        XCTAssertTrue(preview.waitForNonExistence(timeout: 4))
        XCTAssertTrue(previous.exists)
        field.typeText("95")
        checkPreview(preview, "上升 0.35 kg")
        field.typeText(removeFraction + "60")
        checkPreview(preview, "持平")
        app.buttons["weight.cancel"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        XCTAssertEqual(open.value as? String, "63.25 kg，下降 0.35 kg")
    }

    private func checkPreview(_ preview: XCUIElement, _ label: String) {
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        XCTAssertEqual(preview.label, label)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "体重试算 " + label
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSleepSelectionSavesImmediatelyAndClearsOnlyWakeDay() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        TestApp.selectDay("2026-12-17", in: app)
        let open = app.buttons["sleep.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        XCTAssertEqual(open.label, "昨晚睡眠")
        XCTAssertEqual(open.value as? String, "未记录")
        for (index, quality) in ["极好", "好", "一般", "差", "极差"].enumerated() {
            open.tap()
            let choice = app.buttons["sleep.\(5 - index)"]
            XCTAssertTrue(choice.waitForExistence(timeout: 4))
            XCTAssertEqual(choice.label, quality)
            XCTAssertTrue(app.staticTexts["sleep.day"].label.contains("12月17日"))
            XCTAssertEqual(app.buttons["sleep.clear"].exists, index > 0)
            XCTAssertLessThan(app.buttons["sleep.5"].frame.minY, app.buttons["sleep.1"].frame.minY)
            choice.tap()
            XCTAssertTrue(choice.waitForNonExistence(timeout: 4))
            XCTAssertEqual(open.value as? String, quality)
        }
        app.terminate()
        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        let sleep = reopened.buttons["sleep.open"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 4))
        XCTAssertEqual(sleep.value as? String, "未记录")
        TestApp.selectDay("2026-12-17", in: reopened)
        XCTAssertEqual(sleep.value as? String, "极差")
        sleep.tap()
        XCTAssertTrue(reopened.buttons["sleep.1"].isSelected)
        let clear = reopened.buttons["sleep.clear"]
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 4))
        XCTAssertEqual(sleep.value as? String, "未记录")
    }
}
