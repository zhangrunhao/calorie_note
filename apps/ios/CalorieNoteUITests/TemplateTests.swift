import XCTest

@MainActor
final class TemplateTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testFavoriteFromEditorAndUnorderedSearch() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "气泡水", kcal: "0")
        TestApp.addFood(in: app, name: "番茄炒鸡蛋", kcal: nil)
        let meal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '番茄炒鸡蛋'")).firstMatch
        meal.tap()
        let favorite = app.buttons["food.favorite"]
        XCTAssertTrue(favorite.isHittable)
        XCTAssertFalse(app.buttons["draft.date"].exists)
        XCTAssertEqual(favorite.frame.midY, app.buttons["food.more"].frame.midY, accuracy: 2)
        let energy = app.textFields["food.kcal"]
        energy.tap()
        energy.typeText("240")
        app.buttons["收起键盘"].tap()
        favorite.tap()
        let notice = app.staticTexts["food.favoriteNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertTrue(notice.label.contains("已加入常用"))
        XCTAssertFalse(app.buttons["draft.date"].exists)
        capture("编辑饮食加入常用")
        favorite.tap()
        XCTAssertEqual(notice.label, "该食物已在常用模板中")
        XCTAssertEqual(energy.value as? String, "240")
        app.buttons["food.cancel"].tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 4) && meal.label.contains("0 kcal"))
        XCTAssertEqual(app.staticTexts["day.known"].label, "0")

        app.buttons["food.open"].tap()
        assertNewFirst(in: app)
        XCTAssertTrue(app.staticTexts["1 项"].exists)
        XCTAssertFalse(app.staticTexts["历史记录"].exists)
        capture("常用和历史记录")
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("鸡蛋 番茄")
        assertReuseButtons(in: app)
        let template = app.buttons["template.kcal"]
        let history = app.buttons["history.kcal"]
        XCTAssertTrue(template.waitForExistence(timeout: 4) && template.label.contains("240"))
        XCTAssertTrue(history.isHittable && history.label.contains("未填"))
        XCTAssertFalse(app.buttons["添加气泡水"].exists)
        assertNewFirst(in: app)
        capture("乱序搜索")
        app.buttons["food.new"].tap()
        let name = app.textFields["food.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.value as? String, "鸡蛋 番茄")
        XCTAssertTrue(favorite.isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "鸡蛋 番茄")
    }

    func testRawQueryCreatesFromTextOrPlus() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        let clear = app.buttons["entry.clear"]
        let name = app.textFields["food.name"]
        XCTAssertFalse(clear.exists)
        app.buttons["food.newName"].tap()
        XCTAssertTrue(name.exists)
        app.navigationBars.buttons.firstMatch.tap()
        search.typeText(" ")
        XCTAssertEqual(clear.label, "清空搜索")
        XCTAssertFalse(app.staticTexts["清空"].exists)
        app.buttons["food.new"].tap()
        XCTAssertFalse(app.buttons["food.save"].isEnabled)
        name.typeText("茶")
        XCTAssertEqual(name.value as? String, "茶")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        let query = " 茶 叶 "
        search.typeText("茶 叶 ")
        app.buttons["food.new"].tap()
        name.typeText("蛋")
        XCTAssertEqual(name.value as? String, query + "蛋")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, query)
        clear.tap()
        XCTAssertFalse(clear.exists || name.exists)
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].waitForExistence(timeout: 4))
    }

    private func assertReuseButtons(in app: XCUIApplication) {
        let history = app.buttons.matching(identifier: "history.add").firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 4))
        let template = app.buttons["template.add"]
        let arrow = app.buttons["food.new"].frame
        for add in [history, template] {
            XCTAssertEqual(add.frame.width, arrow.width, accuracy: 1)
            XCTAssertEqual(add.frame.height, arrow.height, accuracy: 1)
            XCTAssertEqual(add.frame.midX, arrow.midX, accuracy: 1)
        }
    }

    private func assertNewFirst(in app: XCUIApplication) {
        let create = app.buttons["food.new"]
        let close = app.navigationBars.buttons.firstMatch
        let search = app.textFields["entry.search"]
        XCTAssertEqual(app.buttons.matching(identifier: "food.new").count, 1)
        XCTAssertTrue(create.isHittable && close.isHittable)
        XCTAssertGreaterThanOrEqual(create.frame.minY, search.frame.maxY)
        XCTAssertLessThanOrEqual(create.frame.maxY, app.buttons["管理"].frame.minY)
        XCTAssertGreaterThanOrEqual(create.frame.height, 44)
        XCTAssertGreaterThanOrEqual(create.frame.width, 44)
        let gap = app.scrollViews["entry.results"].frame.minY - search.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThan(gap, 32)
    }

    private func capture(_ title: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testManageTemplates() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "苹果", kcal: "60")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 4))
        let originalID = rows.firstMatch.identifier
        let originalLabel = rows.firstMatch.label
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("苹果\n")
        let historyRow = app.buttons["history.name"]
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4) && historyRow.label.contains("苹果"))
        historyRow.press(forDuration: 1)
        let promote = app.buttons["加入常用"]
        XCTAssertTrue(promote.waitForExistence(timeout: 3))
        promote.tap()
        XCTAssertTrue(app.buttons["template.name"].waitForExistence(timeout: 4))
        XCTAssertFalse(historyRow.exists)

        app.buttons["管理"].tap()
        verifyConflictAndRename(in: app)
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "苹果")
        XCTAssertFalse(app.buttons["添加桃"].exists)
        XCTAssertFalse(app.buttons["添加香梨"].exists)
        historyRow.press(forDuration: 1)
        promote.tap()
        XCTAssertTrue(app.staticTexts["历史记录"].waitForNonExistence(timeout: 4))
        XCTAssertFalse(historyRow.exists)
        deleteReaddedTemplate(in: app)
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4))
        XCTAssertTrue(historyRow.label.contains("苹果"))
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.buttons[originalID].waitForExistence(timeout: 4))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(app.buttons[originalID].label, originalLabel)
        XCTAssertEqual(app.staticTexts["day.known"].label, "60")
    }

    func testDragTemplateOrderPersists() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        TestApp.addFood(in: app, name: "茶丙", kcal: nil)
        app.buttons["food.open"].tap()
        app.buttons["管理"].tap()
        for name in ["茶乙", "茶甲"] {
            app.buttons["template.new"].tap()
            let field = app.textFields["template.name"]
            field.tap()
            field.typeText(name)
            app.buttons["template.save"].tap()
            XCTAssertTrue(editRow(name, in: app).waitForExistence(timeout: 4))
        }
        app.buttons["template.done"].tap()
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("茶\n")
        app.buttons["history.name"].press(forDuration: 1)
        app.buttons["加入常用"].tap()
        assertOrder(["茶丙", "茶甲", "茶乙"], in: app)
        app.buttons["管理"].tap()
        let cells = app.cells
        let start = cells.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5))
        let end = cells.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.15))
        start.press(forDuration: 0.5, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertLessThan(editRow("茶乙", in: app).frame.minY, editRow("茶丙", in: app).frame.minY)
        app.buttons["template.done"].tap()
        XCTAssertEqual(search.value as? String, "茶")
        assertOrder(["茶乙", "茶丙", "茶甲"], in: app)
        app.terminate()
        let reopened = TestApp.launch(id: run)
        defer { reopened.terminate() }
        reopened.buttons["food.open"].tap()
        assertOrder(["茶乙", "茶丙", "茶甲"], in: reopened)
    }

    private func assertOrder(_ names: [String], in app: XCUIApplication) {
        let buttons = names.map { app.buttons["添加" + $0] }
        for button in buttons { XCTAssertTrue(button.waitForExistence(timeout: 4)) }
        let positions = buttons.map { $0.frame.midY }
        XCTAssertEqual(positions, positions.sorted())
    }

    private func editRow(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(format: "identifier == 'template.edit' AND label BEGINSWITH %@", name)
        return app.buttons.matching(predicate).firstMatch
    }

    private func verifyConflictAndRename(in app: XCUIApplication) {
        app.buttons["template.new"].tap()
        let name = app.textFields["template.name"]
        let kcal = app.textFields["template.kcal"]
        let save = app.buttons["template.save"]
        XCTAssertFalse(app.textFields["template.portion"].exists)
        XCTAssertFalse(app.staticTexts["记录日期"].exists)
        XCTAssertFalse(app.staticTexts["备注"].exists)
        name.tap()
        name.typeText("梨")
        save.tap()
        let pear = editRow("梨", in: app)
        XCTAssertTrue(pear.waitForExistence(timeout: 4))
        pear.tap()
        name.tap()
        name.typeText(XCUIKeyboardKey.delete.rawValue + "苹果")
        kcal.tap()
        kcal.typeText("60")
        save.tap()
        XCTAssertTrue(app.staticTexts["该食物已在常用模板中"].exists)
        XCTAssertEqual(name.value as? String, "苹果")
        XCTAssertEqual(kcal.value as? String, "60")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "香梨")
        save.tap()
        XCTAssertTrue(editRow("香梨", in: app).waitForExistence(timeout: 4))
        editRow("苹果", in: app).tap()
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "桃")
        save.tap()
        app.buttons["template.done"].tap()
    }

    private func deleteReaddedTemplate(in app: XCUIApplication) {
        app.buttons["管理"].tap()
        XCTAssertTrue(editRow("香梨", in: app).waitForExistence(timeout: 4))
        let done = app.buttons["template.done"]
        editRow("苹果", in: app).tap()
        app.buttons["template.delete"].tap()
        app.alerts.firstMatch.buttons.matching(identifier: "template.confirm").firstMatch.tap()
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: done)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 4), .completed)
        XCTAssertFalse(editRow("苹果", in: app).exists)
        done.tap()
    }
}

extension TemplateTests {
    func testSaveTemplateThenCancelOrSubmit() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        for submit in [false, true] {
            app.buttons["food.open"].tap()
            app.buttons["food.newName"].tap()
            app.textFields["food.name"].typeText("牛奶")
            let kcal = app.textFields["food.kcal"]
            kcal.tap()
            kcal.typeText("150")
            app.buttons["food.favorite"].tap()
            let notice = app.staticTexts["food.favoriteNotice"]
            XCTAssertTrue(notice.waitForExistence(timeout: 4))
            XCTAssertTrue(notice.label.contains(submit ? "已在常用" : "已加入常用"))
            kcal.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "20")
            XCTAssertEqual(kcal.value as? String, "120")
            if submit {
                app.buttons["food.save"].tap()
                TestApp.waitForHome(in: app)
                XCTAssertEqual(app.staticTexts["day.known"].label, "120")
                XCTAssertTrue(app.staticTexts["1 笔"].exists)
                app.buttons["food.open"].tap()
            } else {
                app.navigationBars.buttons.firstMatch.tap()
            }
            XCTAssertEqual(app.buttons["template.kcal"].label, "150 kcal")
            TestApp.closeEntry(in: app)
            if !submit { XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].exists) }
        }
    }

    func testPromoteHistoryThenCancel() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "茶", kcal: "0")
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.typeText("茶")
        app.buttons["history.kcal"].tap()
        XCTAssertEqual(app.textFields["food.kcal"].value as? String, "0")
        app.buttons["food.favorite"].tap()
        XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["template.name"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["history.name"].exists || app.staticTexts["历史记录"].exists)
        XCTAssertEqual(search.value as? String, "茶")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.staticTexts["1 笔"].exists)
    }
}
