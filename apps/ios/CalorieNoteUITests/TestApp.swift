import XCTest

@MainActor
enum TestApp {
    static func launch(id: UUID) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CALORIE_TEST_ID"] = id.uuidString
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }
}
