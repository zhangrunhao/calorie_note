import XCTest

@MainActor
final class WeightTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testSingleDailyWeight() {
        let id = UUID()
        let app = TestApp.launch(id: id)
        let open = app.buttons["weight.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        XCTAssertEqual(open.label, "体重")
        XCTAssertEqual(open.value as? String, "点击记录")
        open.tap()
        let field = app.textFields["weight.kg"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["晨重"].exists || app.buttons["晚重"].exists)
        field.typeText("65.2")
        let save = app.buttons["weight.save"]
        save.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        for cancel in [true, false] {
            XCTAssertEqual(open.value as? String, "65.2 kg")
            open.tap()
            XCTAssertEqual(field.value as? String, "65.2")
            field.typeText(XCUIKeyboardKey.delete.rawValue + "35")
            XCTAssertEqual(field.value as? String, "65.35")
            app.buttons[cancel ? "weight.cancel" : "weight.save"].tap()
            XCTAssertFalse(app.alerts.firstMatch.exists)
            XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        }
        XCTAssertEqual(open.label, "体重")
        XCTAssertEqual(open.value as? String, "65.35 kg")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "体重读数"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
        let reopened = TestApp.launch(id: id)
        defer { reopened.terminate() }
        XCTAssertEqual(reopened.buttons["weight.open"].value as? String, "65.35 kg")
    }

    func testWeightCalendarKeepsDraft() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let open = app.buttons["weight.open"]
        open.tap()
        let field = app.textFields["weight.kg"]
        field.typeText("62.05")
        XCTAssertFalse(app.buttons["weight.previous"].exists || app.buttons["weight.next"].exists)
        TestApp.selectDay("2026-12-17", in: app, context: "weight")
        XCTAssertEqual(field.value as? String, "62.05")
        app.buttons["weight.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-17")
        XCTAssertEqual(open.value as? String, "62.05 kg")
        open.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "62.05")
        app.buttons["weight.date"].tap()
        app.buttons["calendar.today"].tap()
        XCTAssertEqual(app.buttons["weight.date"].value as? String, "2026-12-18")
        let empty = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != '62.05'"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [empty], timeout: 3), .completed, app.debugDescription)
        XCTAssertFalse(app.buttons["weight.save"].isEnabled)
        app.buttons["weight.cancel"].tap()
        app.buttons["day.date"].tap()
        app.buttons["calendar.today"].tap()
        XCTAssertEqual(open.value as? String, "点击记录")
    }
}
