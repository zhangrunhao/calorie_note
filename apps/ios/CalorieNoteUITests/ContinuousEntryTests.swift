import XCTest

@MainActor
final class ContinuousEntryTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func dragSheetDown(in app: XCUIApplication, closeID: String) {
        let top = app.coordinate(withNormalizedOffset: .zero)
        let button = app.buttons[closeID].frame
        let start = top.withOffset(CGVector(dx: app.frame.midX, dy: button.minY - 10))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    func testDismissWithoutSaving() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let open = app.buttons["food.open"]
        let search = app.textFields["entry.search"]
        for swipe in [false, true, false] {
            open.tap()
            XCTAssertTrue(search.waitForExistence(timeout: 4))
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            XCTAssertFalse(app.staticTexts["entry.known"].exists)
            XCTAssertFalse(app.buttons["entry.done"].exists)
            XCTAssertFalse(search.value as? String == "牛奶")
            if swipe {
                search.tap()
                search.typeText("牛奶\n")
                dragSheetDown(in: app, closeID: "entry.close")
            } else {
                app.buttons["entry.close"].tap()
            }
            XCTAssertTrue(search.waitForNonExistence(timeout: 4))
            XCTAssertTrue(open.isHittable)
            XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].exists)
        }
    }

    func testDiscardSecondLayer() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("牛奶")
        XCTAssertTrue(app.staticTexts["没有匹配的历史记录"].waitForExistence(timeout: 3))
        for swipe in [false, true] {
            app.buttons["food.new"].tap()
            XCTAssertEqual(app.textFields["food.name"].value as? String, "牛奶")
            app.textFields["food.kcal"].typeText("150")
            XCTAssertTrue(app.buttons["food.save"].isHittable)
            XCTAssertFalse(app.buttons["draft.date"].exists)
            if swipe {
                app.buttons["收起键盘"].tap()
                dragSheetDown(in: app, closeID: "food.cancel")
            } else {
                app.buttons["food.cancel"].tap()
            }
            XCTAssertTrue(app.textFields["food.name"].waitForNonExistence(timeout: 4))
            XCTAssertEqual(search.value as? String, "牛奶")
        }
        app.buttons["food.new"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["food.save"].label, "提交")
        XCTAssertTrue((app.textFields["food.kcal"].value as? String ?? "").isEmpty)
        app.buttons["food.save"].tap()
        XCTAssertTrue(app.textFields["food.name"].waitForNonExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(search.isHittable)
        XCTAssertNotEqual(search.value as? String, "牛奶")
        app.buttons["entry.close"].tap()
        XCTAssertTrue(app.staticTexts["1 笔热量未填，未计入"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["day.known"].label, "—")
    }

    func testSearchWithoutMistappingNewAtLargeSize() {
        let app = TestApp.launch(id: UUID(), largeText: true)
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("鸡蛋")
        let create = app.buttons["food.new"]
        XCTAssertTrue(create.isHittable && app.buttons["收起键盘"].isHittable)
        XCTAssertLessThan(create.frame.maxY, search.frame.minY)
        app.staticTexts["没有匹配的常用食物"].tap()
        XCTAssertFalse(app.textFields["food.name"].exists)
        search.typeText(" 番茄")
        create.tap()
        XCTAssertEqual(app.textFields["food.name"].value as? String, "鸡蛋 番茄")
    }

    func testNumericName() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("500")
        XCTAssertFalse(app.buttons["entry.quick"].exists)
        app.buttons["food.new"].tap()
        XCTAssertEqual(app.textFields["food.name"].value as? String, "500")
        XCTAssertTrue((app.textFields["food.kcal"].value as? String ?? "").isEmpty)
        app.buttons["food.save"].tap()
        XCTAssertTrue(app.buttons["添加500"].waitForExistence(timeout: 4))
        app.buttons["entry.close"].tap()
        waitForAmount("—", in: app.staticTexts["day.known"])
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("500") && rows.firstMatch.label.contains("未填"))
    }

    func testHistoryTaps() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["day.date"].tap()
        app.buttons["calendar.2026-12-17"].tap()
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        waitForAmount("150", in: app.staticTexts["day.known"])
        app.buttons["day.date"].tap()
        app.buttons["calendar.today"].tap()
        app.buttons["food.open"].tap()
        let add = app.buttons["添加牛奶"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        app.staticTexts["history.row"].tap()
        XCTAssertFalse(app.textFields["food.name"].exists)
        XCTAssertTrue(add.isHittable)
        add.tap()
        add.tap()
        XCTAssertFalse(app.buttons["撤销"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["entry.close"].tap()
        let home = app.staticTexts["day.known"]
        waitForAmount("300", in: home)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 2)
        let id = rows.firstMatch.identifier
        rows.firstMatch.tap()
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

    private func createMilkTemplate(in app: XCUIApplication) {
        app.buttons["管理"].tap()
        app.buttons["template.new"].tap()
        app.buttons["template.category"].tap()
        app.buttons["牛奶"].tap()
        for (field, value) in [("name", "牛奶250ml"), ("kcal", "150")] {
            let input = app.textFields["template.\(field)"]
            input.tap()
            input.typeText(value)
        }
        app.buttons["template.save"].tap()
        XCTAssertTrue(app.buttons["template.edit"].label.contains("分类：牛奶"))
        app.buttons["template.done"].tap()
    }
}

extension ContinuousEntryTests {
    private func searchMilk(in app: XCUIApplication) -> XCUIElement {
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.addFood(in: app, name: "牛奶500ml", kcal: "300")
        TestApp.selectDay("2026-12-18", in: app)
        app.buttons["food.open"].tap()
        createMilkTemplate(in: app)
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("牛 奶\n")
        XCTAssertTrue(app.buttons["添加牛奶500ml"].waitForExistence(timeout: 4))
        return search
    }

    func testReuseKeepsExactQuery() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let search = searchMilk(in: app)
        for id in ["template.row", "history.row"] {
            XCTAssertFalse(app.buttons[id].exists)
            app.staticTexts[id].tap()
            XCTAssertFalse(app.textFields["food.name"].exists || app.textFields["template.name"].exists)
            XCTAssertFalse(app.staticTexts["entry.notice"].exists)
            XCTAssertEqual(search.value as? String, "牛 奶")
        }
        for name in ["牛奶250ml", "牛奶500ml"] {
            app.buttons["添加" + name].tap()
            XCTAssertEqual(app.staticTexts["entry.notice"].label, "已添加 · " + name)
            XCTAssertEqual(search.value as? String, "牛 奶")
        }
        XCTAssertTrue(app.staticTexts["template.row"].label.contains("150"))
        TestApp.closeEntry(in: app)
        waitForAmount("450", in: app.staticTexts["day.known"])
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 2)
    }

    func testEditReusedHistoryFromHomeKeepsSource() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let search = searchMilk(in: app)
        app.buttons["添加牛奶500ml"].tap()
        XCTAssertEqual(search.value as? String, "牛 奶")
        TestApp.closeEntry(in: app)
        waitForAmount("300", in: app.staticTexts["day.known"])
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        row.tap()
        let name = app.textFields["food.name"]
        XCTAssertEqual(name.value as? String, "牛奶500ml")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "牛奶500ml".count) + "豆浆")
        app.buttons["food.save"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        XCTAssertTrue(row.waitForExistence(timeout: 4) && row.label.contains("豆浆"))
        TestApp.selectDay("2026-12-17", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 4) && row.label.contains("牛奶500ml"))
    }

    func testContinuousEntry() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        app.buttons["food.open"].tap()
        createMilkTemplate(in: app)
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("牛奶\n")
        let add = app.buttons["添加牛奶250ml"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["template.row"].label.contains("分类："))
        for _ in 0..<3 { add.tap() }
        XCTAssertEqual(app.staticTexts["entry.notice"].label, "已添加 · 牛奶250ml")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        TestApp.closeEntry(in: app)
        waitForAmount("450", in: app.staticTexts["day.known"])
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        rows.firstMatch.tap()
        XCTAssertFalse(app.textFields["food.portion"].exists)
        XCTAssertFalse(app.buttons["food.category"].exists)
        let more = app.buttons["food.more"]
        more.tap()
        let note = app.descendants(matching: .any)["food.note"].firstMatch
        note.tap()
        note.typeText("仅本次")
        app.buttons["收起键盘"].tap()
        more.tap()
        more.tap()
        XCTAssertEqual(note.value as? String, "仅本次")
        let name = app.textFields["food.name"]
        let kcal = app.textFields["food.kcal"]
        XCTAssertEqual(name.value as? String, "牛奶250ml")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "500ml")
        XCTAssertEqual(name.value as? String, "牛奶500ml")
        XCTAssertEqual(kcal.value as? String, "150")
        kcal.tap()
        kcal.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "200")
        app.buttons["food.save"].tap()
        waitForAmount("500", in: app.staticTexts["day.known"])
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["food.open"].tap()
        let template = app.staticTexts["template.row"]
        XCTAssertTrue(template.waitForExistence(timeout: 4))
        XCTAssertTrue(template.label.contains("250ml") && template.label.contains("150"))
        let history = app.staticTexts["history.row"]
        XCTAssertTrue(history.label.contains("500ml") && history.label.contains("200"))
        TestApp.closeEntry(in: app)
        app.terminate()
        verifyMilkRecords(run)
    }

    private func verifyMilkRecords(_ run: UUID) {
        let reopened = TestApp.launch(id: run)
        defer { reopened.terminate() }
        waitForAmount("500", in: reopened.staticTexts["day.known"])
        let rows = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("500ml"))
        XCTAssertFalse(rows.element(boundBy: 0).label.contains("仅本次"))
        XCTAssertTrue(rows.element(boundBy: 1).label.contains("250ml"))
        rows.element(boundBy: 0).tap()
        reopened.buttons["food.more"].tap()
        XCTAssertEqual(reopened.buttons["food.category"].label, "牛奶")
        XCTAssertEqual(reopened.descendants(matching: .any)["food.note"].firstMatch.value as? String, "仅本次")
    }

    private func dragVisibleResults(in app: XCUIApplication) {
        // The scroll view's accessibility frame extends behind the keyboard, even for a short list.
        let results = app.scrollViews["entry.results"]
        let visibleHeight = min(results.frame.maxY, app.keyboards.firstMatch.frame.minY) - results.frame.minY
        XCTAssertGreaterThan(visibleHeight, 0)
        let top = results.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        let start = top.withOffset(CGVector(dx: 0, dy: visibleHeight * 0.65))
        let end = top.withOffset(CGVector(dx: 0, dy: visibleHeight * 0.15))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    func testScrollDismissesSearchAndClearRefocuses() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        createMilkTemplate(in: app)
        let search = app.textFields["entry.search"]
        let keyboard = app.keyboards.firstMatch
        let add = app.buttons["添加牛奶250ml"]
        search.tap()
        search.typeText("牛奶")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        XCTAssertTrue(app.staticTexts["entry.notice"].waitForExistence(timeout: 4))
        XCTAssertTrue(keyboard.exists)
        add.swipeUp()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "牛奶")
        add.tap()
        XCTAssertFalse(keyboard.exists)
        app.buttons["food.new"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        app.buttons["food.cancel"].tap()
        XCTAssertTrue(app.textFields["food.name"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        search.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "牛奶")
        dragVisibleResults(in: app)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        app.buttons["entry.clear"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["entry.clear"].exists)
        search.typeText("面包")
        XCTAssertEqual(search.value as? String, "面包")
        XCTAssertTrue(app.staticTexts["没有匹配的常用食物"].waitForExistence(timeout: 4))
        XCTAssertFalse(add.exists)
        XCTAssertTrue(keyboard.exists)
        TestApp.closeEntry(in: app)
        waitForAmount("300", in: app.staticTexts["day.known"])
        XCTAssertTrue(app.staticTexts["2 笔"].exists)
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
        let search = app.textFields["entry.search"]
        let keyboard = app.keyboards.firstMatch
        search.tap()
        search.typeText("样本")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        XCTAssertFalse(oldest.exists && oldest.isHittable)
        app.staticTexts["history.row"].firstMatch.swipeUp()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        let results = app.scrollViews["entry.results"]
        results.swipeUp()
        XCTAssertTrue(oldest.isHittable)
        search.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        dragVisibleResults(in: app)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "样本")
        XCTAssertTrue(oldest.isHittable)
        oldest.tap()
        XCTAssertFalse(keyboard.exists)
        let manage = app.buttons["管理"]
        XCTAssertFalse(manage.exists && manage.isHittable)
        app.buttons["entry.clear"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        XCTAssertTrue(manage.isHittable)
        XCTAssertTrue(oldest.isHittable)
        app.buttons["entry.close"].tap()
        XCTAssertTrue(app.staticTexts["12 笔热量未填，未计入"].waitForExistence(timeout: 4))
    }

    private func waitForAmount(_ expected: String, in amount: XCUIElement,
                               file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let loaded = XCTNSPredicateExpectation(predicate: matches, object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 5), .completed, file: file, line: line)
        XCTAssertEqual(amount.label, expected, file: file, line: line)
    }
}
