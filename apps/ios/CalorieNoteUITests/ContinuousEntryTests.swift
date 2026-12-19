import XCTest

@MainActor
final class ContinuousEntryTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testSearchAndQuick() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        search.tap()
        search.typeText("500")
        app.buttons["food.new"].tap()
        let name = app.textFields["food.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertEqual(name.value as? String, "500")
        XCTAssertTrue((app.textFields["food.portion"].value as? String ?? "").isEmpty)
        let kcal = app.textFields["food.kcal"]
        kcal.typeText("1")
        XCTAssertEqual(kcal.value as? String, "1")
        app.buttons["food.cancel"].tap()
        let total = app.staticTexts["entry.known"]
        waitForAmount("—", in: total)
        app.buttons["day.previous"].tap()
        XCTAssertEqual(search.value as? String, "500")
        waitForAmount("—", in: total)
        let quick = app.buttons["entry.quick"]
        XCTAssertEqual(quick.label, "快速记录 500 kcal")
        quick.tap()
        XCTAssertEqual(app.staticTexts["entry.notice"].label, "已添加 · 500 kcal")
        waitForAmount("500", in: total)
        XCTAssertEqual(total.label, "500")
        XCTAssertFalse(quick.exists)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        app.buttons["entry.done"].tap()
        waitForAmount("500", in: app.staticTexts["day.known"])
        XCTAssertTrue(app.staticTexts["昨天"].exists)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("未命名"))
        app.buttons["food.open"].tap()
        // A visible template proves the combined results have loaded, unlike the initial empty count.
        app.buttons["管理"].tap()
        app.buttons["template.new"].tap()
        app.textFields["template.name"].tap()
        app.textFields["template.name"].typeText("苹果")
        app.buttons["template.save"].tap()
        app.buttons["template.done"].tap()
        XCTAssertTrue(app.buttons["添加苹果"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["0 项"].exists)
        XCTAssertFalse(app.buttons["添加未命名"].exists)
    }

    func testHistoryTaps() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        app.buttons["day.previous"].tap()
        app.buttons["food.new"].tap()
        let name = app.textFields["food.name"]
        name.typeText("牛奶")
        let kcal = app.textFields["food.kcal"]
        kcal.tap()
        kcal.typeText("150")
        app.buttons["food.save"].tap()
        let total = app.staticTexts["entry.known"]
        waitForAmount("150", in: total)
        app.buttons["day.next"].tap()
        waitForAmount("—", in: total)
        let add = app.buttons["添加牛奶"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '牛奶'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["调整本次记录"].waitForExistence(timeout: 3))
        XCTAssertEqual(name.value as? String, "牛奶")
        XCTAssertEqual(kcal.value as? String, "150")
        XCTAssertFalse(app.staticTexts["draft.destination"].exists)
        app.buttons["food.cancel"].tap()
        waitForAmount("—", in: total)
        add.tap()
        add.tap()
        waitForAmount("300", in: total)
        XCTAssertEqual(total.label, "300")
        XCTAssertFalse(app.buttons["撤销"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["entry.done"].tap()
        let home = app.staticTexts["day.known"]
        waitForAmount("300", in: home)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 2)
        let row = rows.firstMatch
        let id = row.identifier
        row.tap()
        app.buttons["food.delete"].tap()
        let alert = app.alerts.firstMatch
        alert.buttons.matching(identifier: "delete.cancel").firstMatch.tap()
        app.buttons["food.cancel"].tap()
        waitForAmount("300", in: home)
        XCTAssertEqual(rows.count, 2)
        app.buttons[id].tap()
        app.buttons["food.delete"].tap()
        alert.buttons.matching(identifier: "delete.confirm").firstMatch.tap()
        waitForAmount("150", in: home)
        XCTAssertEqual(rows.count, 1)
        XCTAssertFalse(app.buttons[id].exists)
    }

    func testContinuousEntry() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        app.buttons["food.open"].tap()
        let total = app.staticTexts["entry.known"]
        waitForAmount("—", in: total)
        let manage = app.buttons["管理"]
        XCTAssertTrue(manage.waitForExistence(timeout: 3))
        manage.tap()
        app.buttons["template.new"].tap()
        app.buttons["template.category"].tap()
        app.buttons["牛奶"].tap()
        for (field, value) in [("name", "牛奶"), ("portion", "250ml"), ("kcal", "150")] {
            let input = app.textFields["template.\(field)"]
            input.tap()
            input.typeText(value)
        }
        app.buttons["template.save"].tap()
        let managed = app.buttons["template.edit"]
        XCTAssertTrue(managed.waitForExistence(timeout: 4))
        XCTAssertTrue(managed.label.contains("分类：牛奶"), managed.debugDescription)
        app.buttons["template.done"].tap()
        waitForAmount("—", in: total)
        let search = app.textFields["entry.search"]
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        search.typeText("牛奶\n")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        let add = app.buttons["添加牛奶"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        XCTAssertEqual(app.staticTexts["entry.notice"].label, "已添加 · 牛奶")
        waitForAmount("150", in: total)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["template.row"].tap()
        XCTAssertTrue(app.staticTexts["调整本次记录"].waitForExistence(timeout: 3))
        let portion = app.textFields["food.portion"]
        let kcal = app.textFields["food.kcal"]
        XCTAssertEqual(portion.value as? String, "250ml")
        portion.tap()
        portion.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "500ml")
        XCTAssertEqual(portion.value as? String, "500ml")
        XCTAssertEqual(kcal.value as? String, "150")
        kcal.tap()
        kcal.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "300")
        app.buttons["food.save"].tap()
        XCTAssertEqual(app.staticTexts["entry.notice"].label, "已添加 · 牛奶")
        waitForAmount("450", in: total)
        XCTAssertEqual(total.label, "450")
        XCTAssertFalse(app.buttons["撤销"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let template = app.buttons["template.row"]
        XCTAssertTrue(template.label.contains("分类：牛奶"), template.debugDescription)
        XCTAssertTrue(template.label.contains("250ml") && template.label.contains("150"))
        let history = app.buttons["history.row"]
        XCTAssertTrue(history.label.contains("分类：牛奶"), history.debugDescription)
        XCTAssertTrue(history.label.contains("500ml") && history.label.contains("300"))
        app.buttons["entry.done"].tap()
        waitForAmount("450", in: app.staticTexts["day.known"])
        app.terminate()

        let reopened = TestApp.launch(id: run)
        defer { reopened.terminate() }
        waitForAmount("450", in: reopened.staticTexts["day.known"])
        let rows = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("500ml"))
        XCTAssertTrue(rows.element(boundBy: 1).label.contains("250ml"))
    }

    func testScrollHistory() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        for number in 1...11 {
            app.buttons["food.new"].tap()
            app.textFields["food.name"].typeText("样本\(number)")
            app.buttons["food.save"].tap()
            XCTAssertTrue(app.buttons["添加样本\(number)"].waitForExistence(timeout: 4))
        }
        let oldest = app.buttons["添加样本1"]
        XCTAssertFalse(oldest.exists && oldest.isHittable)
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertTrue(oldest.isHittable)
        oldest.tap()
        XCTAssertTrue(app.staticTexts["12 笔热量未填，未计入"].waitForExistence(timeout: 4))
    }

    private func waitForAmount(_ expected: String, in amount: XCUIElement,
                               file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let loaded = XCTNSPredicateExpectation(predicate: matches, object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 5), .completed, file: file, line: line)
    }
}
