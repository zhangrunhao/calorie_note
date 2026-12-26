import XCTest

@MainActor
enum TestApp {
    static func addFood(in app: XCUIApplication, name: String, kcal: String?) {
        app.buttons["food.open"].tap()
        app.buttons["food.new"].tap()
        app.textFields["food.name"].typeText(name)
        if let kcal {
            let field = app.textFields["food.kcal"]
            field.tap()
            field.typeText(kcal)
        }
        app.buttons["food.save"].tap()
        waitForHome(in: app)
    }

    static func dragSheetDown(in app: XCUIApplication, closeID: String) {
        let top = app.coordinate(withNormalizedOffset: .zero)
        let button = app.buttons[closeID].frame
        let start = top.withOffset(CGVector(dx: app.frame.midX, dy: button.minY - 8))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    static func waitForHome(in app: XCUIApplication) {
        let open = app.buttons["food.open"]
        XCTAssertTrue(open.isHittable || open.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // During a native pop the destination can already be hittable while its predecessor is still visible.
        for field in [app.textFields["food.name"], app.textFields["entry.search"]] {
            XCTAssertTrue(!field.exists || field.waitForNonExistence(timeout: 4))
        }
    }

    static func setContinuous(_ enabled: Bool = true, in app: XCUIApplication) {
        let toggle = app.buttons["entry.continuous"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        if toggle.isSelected != enabled { toggle.tap() }
        XCTAssertEqual(toggle.isSelected, enabled)
    }

    static func waitForSearch(in app: XCUIApplication) {
        let search = app.textFields["entry.search"]
        let toggle = app.buttons["entry.continuous"]
        XCTAssertTrue(search.isHittable || search.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(toggle.isEnabled || toggle.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    }

    static func closeEntry(in app: XCUIApplication) {
        waitForSearch(in: app)
        app.navigationBars.buttons.firstMatch.tap()
        waitForHome(in: app)
    }

    static func swipeBack(in app: XCUIApplication, cancel: Bool = false) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.003, dy: 0.43))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: cancel ? 0.14 : 0.9, dy: 0.43))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: cancel ? .slow : .fast,
                    thenHoldForDuration: cancel ? 0.4 : 0)
    }

    static func selectDay(_ iso: String, in app: XCUIApplication, context: String = "day") {
        let button = app.buttons["\(context).date"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        app.buttons["calendar.\(iso)"].tap()
        XCTAssertEqual(button.value as? String, iso)
    }

    static func openDaySettings(in app: XCUIApplication) {
        app.buttons["ledger.more"].tap()
        app.buttons["day.settings"].tap()
        XCTAssertTrue(app.switches["day.exclude"].firstMatch.waitForExistence(timeout: 4))
    }

    static func openNote(in app: XCUIApplication) {
        app.buttons["ledger.more"].tap()
        app.buttons["day.note"].tap()
        XCTAssertTrue(app.textViews["detail.note"].waitForExistence(timeout: 4))
    }

    static func openSettings(in app: XCUIApplication) {
        app.buttons["ledger.more"].tap()
        app.buttons["其他设置"].tap()
        XCTAssertTrue(app.navigationBars["其他设置"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["goal.open"].waitForExistence(timeout: 4))
    }

    static func returnHome(in app: XCUIApplication) {
        let bar = app.navigationBars["其他设置"]
        XCTAssertTrue(bar.waitForExistence(timeout: 4))
        bar.buttons.firstMatch.tap()
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"),
                                                object: app.buttons["ledger.more"])
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 4), .completed)
    }

    static func openGoals(in app: XCUIApplication) {
        openSettings(in: app)
        app.buttons["goal.open"].tap()
        XCTAssertTrue(app.textFields["goal.default"].waitForExistence(timeout: 4))
    }

    static func replaceGoalInput(in app: XCUIApplication, with text: String) {
        let field = app.textFields["goal.default"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        let count = (field.value as? String)?.count ?? 0
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + text)
    }

    static func setGoal(in app: XCUIApplication, target: String) {
        openGoals(in: app)
        replaceGoalInput(in: app, with: target)
        app.buttons["goal.save"].tap()
        XCTAssertTrue(app.textFields["goal.default"].waitForNonExistence(timeout: 4))
        returnHome(in: app)
    }

    static func selectStyle(_ key: String, in app: XCUIApplication) {
        openSettings(in: app)
        let open = app.buttons["style.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        open.tap()
        let option = app.buttons["style." + key]
        XCTAssertTrue(option.waitForExistence(timeout: 4))
        option.tap()
        XCTAssertTrue(option.waitForNonExistence(timeout: 4))
        XCTAssertEqual(open.value as? String, key == "ring" ? "餐盘圆环" : "半弧刻度")
        returnHome(in: app)
    }

    static func dragVisibleResults(in app: XCUIApplication) {
        // The scroll view's accessibility frame extends behind the keyboard, even for a short list.
        let results = app.scrollViews["entry.results"]
        let visibleHeight = min(results.frame.maxY, app.keyboards.firstMatch.frame.minY) - results.frame.minY
        XCTAssertGreaterThan(visibleHeight, 0)
        let top = results.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        let start = top.withOffset(CGVector(dx: 0, dy: visibleHeight * 0.65))
        let end = top.withOffset(CGVector(dx: 0, dy: visibleHeight * 0.15))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    static func waitForAmount(_ expected: String, in amount: XCUIElement,
                              file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let loaded = XCTNSPredicateExpectation(predicate: matches, object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 5), .completed, file: file, line: line)
        XCTAssertEqual(amount.label, expected, file: file, line: line)
    }

    static func launch(id: UUID, largeText: Bool = false,
                       slowEntry: Bool = false, failOnce: String? = nil,
                       restoreFixture: String? = nil, upgradeFailure: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CALORIE_TEST_ID"] = id.uuidString
        if slowEntry { app.launchEnvironment["CALORIE_SLOW_ENTRY"] = "1" }
        app.launchEnvironment["CALORIE_FAIL_ENTRY"] = failOnce
        #if CALORIE_TESTING
        app.launchEnvironment["CALORIE_RESTORE_FIXTURE"] = restoreFixture
        app.launchEnvironment["CALORIE_UPGRADE_FAILURE"] = upgradeFailure
        #endif
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        }
        app.launch()
        return app
    }
}
