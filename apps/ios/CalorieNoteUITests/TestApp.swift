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
        closeEntry(in: app)
    }

    static func closeEntry(in app: XCUIApplication) {
        XCTAssertTrue(app.textFields["food.name"].waitForNonExistence(timeout: 4))
        app.buttons["entry.close"].tap()
        XCTAssertTrue(app.textFields["entry.search"].waitForNonExistence(timeout: 4))
    }

    static func selectDay(_ iso: String, in app: XCUIApplication, context: String = "day") {
        let button = app.buttons["\(context).date"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        app.buttons["calendar.\(iso)"].tap()
        XCTAssertEqual(button.value as? String, iso)
    }

    static func openDetails(in app: XCUIApplication) {
        app.buttons["ledger.more"].tap()
        app.buttons["每日详情"].tap()
        XCTAssertTrue(app.textFields["day.target"].waitForExistence(timeout: 4))
    }

    static func openGoals(in app: XCUIApplication) {
        app.buttons["ledger.more"].tap()
        app.buttons["其他设置"].tap()
        app.buttons["热量目标"].tap()
        XCTAssertTrue(app.textFields["goal.default"].waitForExistence(timeout: 4))
    }

    static func setDefaultGoal(in app: XCUIApplication, target: String, delta: String) {
        openGoals(in: app)
        for (key, text) in [("goal.default", target), ("goal.delta", delta)] {
            let input = app.textFields[key]
            input.tap()
            input.typeText(text)
        }
        app.buttons["settings.save"].tap()
    }

    static func launch(id: UUID) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CALORIE_TEST_ID"] = id.uuidString
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }
}
