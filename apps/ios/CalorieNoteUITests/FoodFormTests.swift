import XCTest

@MainActor
final class FoodFormTests: XCTestCase {
    func testSlowSubmitKeepsSubmittedDraft() {
        continueAfterFailure = false
        let app = TestApp.launch(id: UUID(), slowEntry: true, failOnce: "茶")
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        app.buttons["food.new"].tap()
        app.textFields["food.name"].typeText("茶")
        let kcal = app.textFields["food.kcal"]
        kcal.tap()
        kcal.typeText("12")
        let save = app.buttons["food.save"]
        save.tap()
        XCTAssertEqual(save.value as? String, "保存中")
        // The keyboard can still send input to its first responder without a tap on the field.
        app.typeText("9")
        XCTAssertEqual(kcal.value as? String, "12")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["茶添加失败，请重试"].waitForExistence(timeout: 8))
        XCTAssertEqual(kcal.value as? String, "12")
        XCTAssertTrue(save.isEnabled)
        kcal.typeText("0")
        XCTAssertEqual(kcal.value as? String, "120")
        save.tap()
        XCTAssertTrue(app.buttons["food.open"].waitForExistence(timeout: 10))
        TestApp.waitForHome(in: app)
        TestApp.waitForAmount("120", in: app.staticTexts["day.known"])
        XCTAssertTrue(app.staticTexts["1 笔"].exists)
    }
}
