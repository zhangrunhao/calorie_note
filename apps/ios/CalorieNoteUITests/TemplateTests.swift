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
        let energy = app.textFields["food.kcal"]
        energy.tap()
        energy.typeText("240")
        app.buttons["收起键盘"].tap()
        favorite.tap()
        let notice = app.staticTexts["food.favoriteNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertTrue(notice.label.contains("已加入常用"))
        capture("编辑饮食加入常用")
        favorite.tap()
        XCTAssertEqual(notice.label, "该食物已在常用模板中")
        XCTAssertEqual(energy.value as? String, "240")
        app.buttons["food.cancel"].tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 4) && meal.label.contains("未填"))
        XCTAssertEqual(app.staticTexts["day.known"].label, "0")

        app.buttons["food.open"].tap()
        let quickAdd = app.buttons["添加气泡水"]
        XCTAssertTrue(quickAdd.waitForExistence(timeout: 4))
        XCTAssertGreaterThanOrEqual(quickAdd.frame.width, 44)
        XCTAssertGreaterThanOrEqual(quickAdd.frame.height, 44)
        assertNewInHeader(in: app)
        XCTAssertTrue(app.staticTexts["1 项"].exists && app.staticTexts["2 项"].exists)
        capture("常用和历史记录")
        let search = app.textFields["entry.search"]
        search.tap()
        search.typeText("鸡蛋 番茄")
        let template = app.staticTexts["template.row"]
        let history = app.staticTexts["history.row"]
        XCTAssertTrue(template.waitForExistence(timeout: 4) && template.label.contains("240"))
        XCTAssertTrue(history.isHittable && history.label.contains("未填"))
        XCTAssertFalse(app.buttons["添加气泡水"].exists)
        assertNewInHeader(in: app)
        capture("乱序搜索")
        app.buttons["food.new"].tap()
        XCTAssertEqual(app.textFields["food.name"].value as? String, "鸡蛋 番茄")
        XCTAssertFalse(favorite.exists)
        app.buttons["food.cancel"].tap()
        XCTAssertEqual(search.value as? String, "鸡蛋 番茄")
    }

    private func assertNewInHeader(in app: XCUIApplication) {
        let create = app.buttons["food.new"]
        let close = app.buttons["entry.close"]
        let search = app.textFields["entry.search"]
        XCTAssertEqual(app.buttons.matching(identifier: "food.new").count, 1)
        XCTAssertTrue(create.isHittable && close.isHittable)
        XCTAssertEqual(create.frame.midY, close.frame.midY, accuracy: 1)
        XCTAssertLessThan(create.frame.maxX, close.frame.minX)
        XCTAssertLessThan(create.frame.maxY, search.frame.minY)
        XCTAssertGreaterThanOrEqual(create.frame.height, 44)
        let gap = app.scrollViews["entry.results"].frame.minY - search.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThan(gap, 44, "搜索框和结果之间不应再占用一整行")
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
        let historyRow = app.staticTexts["history.row"]
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4) && historyRow.label.contains("苹果"))
        historyRow.press(forDuration: 1)
        let promote = app.buttons["加入常用"]
        XCTAssertTrue(promote.waitForExistence(timeout: 3))
        promote.tap()
        XCTAssertTrue(app.staticTexts["template.row"].waitForExistence(timeout: 4))
        XCTAssertFalse(historyRow.exists)

        app.buttons["管理"].tap()
        verifyConflictAndRename(in: app)
        XCTAssertTrue(historyRow.waitForExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "苹果")
        XCTAssertFalse(app.buttons["添加桃"].exists)
        XCTAssertFalse(app.buttons["添加香梨"].exists)
        historyRow.press(forDuration: 1)
        promote.tap()
        XCTAssertTrue(app.staticTexts["没有匹配的历史记录"].waitForExistence(timeout: 4))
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
