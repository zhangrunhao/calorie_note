import XCTest

@MainActor
final class LedgerTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testSeparateHomeAndEntryActions() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let weight = app.buttons["weight.open"]
        let sleep = app.buttons["sleep.open"]
        XCTAssertTrue(weight.waitForExistence(timeout: 4))
        XCTAssertEqual(weight.label, "今日体重")
        XCTAssertTrue(sleep.isHittable)
        XCTAssertEqual(sleep.label, "昨晚睡眠")
        XCTAssertGreaterThanOrEqual(weight.frame.height, 44)
        XCTAssertGreaterThanOrEqual(sleep.frame.height, 44)
        XCTAssertEqual(sleep.frame.midY, weight.frame.midY, accuracy: 1)
        XCTAssertLessThanOrEqual(weight.frame.maxX, sleep.frame.minX)
        weight.tap()
        XCTAssertTrue(app.textFields["weight.kg"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["weight.date"].exists)
        app.buttons["weight.cancel"].tap()
        app.buttons["food.open"].tap()
        let arrow = app.buttons["food.new"]
        XCTAssertTrue(arrow.waitForExistence(timeout: 4))
        XCTAssertGreaterThanOrEqual(arrow.frame.minY, app.textFields["entry.search"].frame.maxY)
        arrow.tap()
        app.textFields["food.name"].typeText("样本")
        app.buttons["food.save"].tap()
        TestApp.waitForHome(in: app)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["food.favorite"].isHittable)
        XCTAssertFalse(app.buttons["draft.date"].exists)
        app.buttons["food.more"].tap()
        XCTAssertTrue(app.buttons["draft.date"].isHittable)
    }

    func testHomeOrderAndLongDay() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let name = "全麦面包夹芝士生菜番茄和煎鸡胸肉三明治"
        let oldest = addLongDay(in: app, name: name)
        let firstRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        TestApp.selectDay("2026-12-17", in: app)
        XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].waitForExistence(timeout: 4))
        TestApp.selectDay("2026-12-18", in: app)
        let total = app.staticTexts["day.known"]
        let weight = app.buttons["weight.open"]
        XCTAssertTrue(firstRow.waitForExistence(timeout: 4))
        XCTAssertTrue(total.isHittable && weight.isHittable)
        XCTAssertLessThan(total.frame.minY, weight.frame.minY)
        XCTAssertLessThan(weight.frame.minY, firstRow.frame.minY)
        XCTAssertTrue(app.staticTexts["20 笔"].exists)
        XCTAssertFalse(app.buttons["记体重"].exists)
        let footer = app.buttons["food.open"]
        let position = footer.frame
        for _ in 0..<4 { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertFalse(total.isHittable)
        XCTAssertTrue(footer.isHittable)
        XCTAssertEqual(footer.frame, position)
        XCTAssertTrue(oldest.isHittable)
        XCTAssertLessThanOrEqual(oldest.frame.maxY, footer.frame.minY)
        attachHome("长名称与末笔")
        oldest.tap()
        let field = app.textFields["food.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, name)
        app.buttons["food.cancel"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.selectDay("2026-12-18", in: app)
        XCTAssertTrue(total.isHittable && weight.isHittable)
    }

    func testPartialThenZero() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setGoal(in: app, target: "1800")
        XCTAssertFalse(app.staticTexts["day.limit"].exists || app.staticTexts["目标 1,800 kcal"].exists)
        XCTAssertFalse(app.staticTexts["未设热量目标"].exists)
        assertEmptyDay(in: app)
        XCTAssertEqual(app.staticTexts["day.balance"].label, "剩余 1,800 kcal")
        attachHome("空白日汇总")
        TestApp.addFood(in: app, name: "牛奶250ml", kcal: "150")
        TestApp.addFood(in: app, name: "三明治", kcal: "300")
        TestApp.addFood(in: app, name: "气泡水", kcal: nil)
        let water = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '气泡水'")).firstMatch
        XCTAssertTrue(water.waitForExistence(timeout: 4) && water.label.contains("0 kcal"))
        assertAmount("450", in: app)
        XCTAssertFalse(app.staticTexts["1 笔热量未填，未计入"].exists || app.staticTexts["已知热量"].exists)
        XCTAssertEqual(app.staticTexts["day.balance"].label, "剩余 1,350 kcal")
        XCTAssertEqual(app.staticTexts["day.balance"].value as? String, "减脂范围")
        // Identifier lookup also matches day.balance's accessibility value, not just visible labels.
        let badge = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["减脂范围", "✓ 减脂范围"]))
        XCTAssertFalse(badge.firstMatch.exists || app.staticTexts["day.mealScale"].exists)
        attachHome("只填名称也显示差额")
        water.tap()
        let field = app.textFields["food.kcal"]
        fill(field, with: "0")
        app.buttons["food.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        water.tap()
        XCTAssertEqual(field.value as? String, "0")
        app.buttons["food.cancel"].tap()
        assertAmount("450", in: app)
        XCTAssertEqual(app.staticTexts["day.balance"].label, "剩余 1,350 kcal")
        XCTAssertTrue(app.staticTexts["3 笔"].exists)
        XCTAssertLessThan(app.staticTexts["day.known"].frame.midX, app.staticTexts["day.balance"].frame.midX)
        attachHome("首页汇总")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '三明治'")).firstMatch.tap()
        fill(app.textFields["food.kcal"], with: "100", replacing: "300")
        app.buttons["food.save"].tap()
        assertAmount("250", in: app)
        XCTAssertFalse(app.staticTexts["day.mealScale"].exists)
    }

    func testMealShareWhenGoalChanges() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        assertAmount("150", in: app)
        let milk = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '牛奶'")).firstMatch
        let height = milk.frame.height
        attachHome("无目标明细")
        TestApp.setGoal(in: app, target: "2200")
        XCTAssertEqual(app.staticTexts["day.balance"].label, "剩余 2,050 kcal")
        attachHome("单笔占比")
        for (name, amount) in [("午餐便当", "880"), ("牛肉面套餐", "881"), ("烤肉套餐", "1320"), ("聚餐", "1321")] {
            TestApp.addFood(in: app, name: name, kcal: amount)
        }
        assertAmount("4,552", in: app)
        XCTAssertEqual(app.staticTexts["day.balance"].label, "超出 2,352 kcal")
        XCTAssertEqual(app.staticTexts["day.balance"].value as? String, "热量超标")
        XCTAssertFalse(app.staticTexts["day.mealScale"].exists)
        XCTAssertEqual(milk.frame.height, height, accuracy: 1)
        attachHome("单笔占比三色边界")

        TestApp.setGoal(in: app, target: "1200")
        XCTAssertEqual(app.staticTexts["day.balance"].label, "超出 3,352 kcal")
        XCTAssertEqual(milk.frame.height, height, accuracy: 1)
        attachHome("修改目标与超过整行")
    }
}

extension LedgerTests {
    func testCreateAndRelaunch() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        TestApp.addFood(in: app, name: "一餐", kcal: "600")
        assertAmount("600", in: app)
        app.terminate()

        let reopened = TestApp.launch(id: run)
        assertAmount("600", in: reopened)
        let rows = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("一餐"))
        reopened.terminate()

        let fresh = TestApp.launch(id: UUID())
        assertEmptyDay(in: fresh)
        fresh.terminate()
    }

    func testNewEntryInheritsTomorrowWithoutDateField() {
        let app = TestApp.launch(id: UUID())
        assertEmptyDay(in: app)
        TestApp.selectDay("2026-12-19", in: app)
        app.buttons["food.open"].tap()
        app.buttons["food.new"].tap()
        XCTAssertFalse(app.buttons["food.save"].isEnabled)
        XCTAssertFalse(app.staticTexts["draft.destination"].exists)
        XCTAssertFalse(app.buttons["draft.date"].exists)
        let field = app.textFields["food.kcal"]
        field.tap()
        field.typeText("0")
        XCTAssertFalse(app.buttons["food.save"].isEnabled)
        fill(app.textFields["food.name"], with: "饮料")
        app.buttons["food.save"].tap()
        TestApp.waitForHome(in: app)
        assertAmount("0", in: app)
        XCTAssertTrue(app.staticTexts["饮食明细"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["day.mealScale"].exists)
        XCTAssertFalse(app.staticTexts["这天还没有饮食记录"].exists)
        XCTAssertTrue(app.buttons["day.date"].label.contains("明天"))
        TestApp.selectDay("2026-12-18", in: app)
        assertEmptyDay(in: app)
        app.terminate()
    }

    func testMoveCancelAndDelete() {
        let run = UUID()
        let first = TestApp.launch(id: run)
        TestApp.addFood(in: first, name: "晚餐", kcal: "600")
        assertAmount("600", in: first)
        first.terminate()

        let app = TestApp.launch(id: run)
        assertAmount("600", in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        let id = row.identifier
        row.tap()
        XCTAssertFalse(app.buttons["draft.date"].exists)
        app.buttons["food.more"].tap()
        TestApp.selectDay("2026-12-17", in: app, context: "draft")
        XCTAssertEqual(app.textFields["food.kcal"].value as? String, "600")
        app.buttons["food.cancel"].tap()
        assertAmount("600", in: app)
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-18")
        row.tap()
        app.buttons["food.more"].tap()
        TestApp.selectDay("2026-12-17", in: app, context: "draft")
        app.buttons["food.save"].tap()
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-17")
        assertAmount("600", in: app)
        XCTAssertEqual(row.identifier, id)
        TestApp.selectDay("2026-12-18", in: app)
        assertEmptyDay(in: app)
        XCTAssertFalse(row.exists)
        TestApp.selectDay("2026-12-17", in: app)
        assertAmount("600", in: app)

        row.tap()
        app.buttons["food.delete"].tap()
        // SwiftUI can expose a nested accessibility button with the same ID.
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons.matching(identifier: "delete.cancel").firstMatch.tap()
        app.buttons["food.cancel"].tap()
        assertAmount("600", in: app)
        row.tap()
        app.buttons["food.delete"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons.matching(identifier: "delete.confirm").firstMatch.tap()
        assertEmptyDay(in: app)
        app.terminate()

        let reopened = TestApp.launch(id: run)
        TestApp.selectDay("2026-12-17", in: reopened)
        assertEmptyDay(in: reopened)
        XCTAssertFalse(reopened.buttons[id].exists)
        reopened.terminate()
    }

    func testNameOnlyShowsZeroButEditsAsBlank() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        assertEmptyDay(in: app)
        app.buttons["food.open"].tap()
        app.buttons["food.new"].tap()
        fill(app.textFields["food.name"], with: "Oats")
        app.buttons["food.save"].tap()
        TestApp.waitForHome(in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Oats") && row.label.contains("0 kcal"))
        XCTAssertFalse(app.staticTexts["这天还没有饮食记录"].exists || app.staticTexts["day.mealScale"].exists)
        assertAmount("0", in: app)
        let originalID = row.identifier
        row.tap()
        let field = app.textFields["food.kcal"]
        XCTAssertTrue(field.waitForExistence(timeout: 4) && (field.value as? String ?? "").isEmpty)
        fill(field, with: "80")
        app.buttons["food.save"].tap()
        assertAmount("80", in: app)
        XCTAssertEqual(row.identifier, originalID)
        XCTAssertTrue(row.label.contains("80 kcal"))
        XCTAssertTrue(app.staticTexts["1 笔"].exists)
    }

    func testDuplicateEditsAndMoveRemainIndependent() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        assertEmptyDay(in: app)
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        for _ in 0..<2 {
            app.buttons["food.new"].tap()
            fill(app.textFields["food.name"], with: "Milk250ml")
            XCTAssertFalse(app.textFields["food.portion"].exists)
            fill(app.textFields["food.kcal"], with: "150")
            app.buttons["food.save"].tap()
            TestApp.waitForSearch(in: app)
        }
        TestApp.closeEntry(in: app)
        assertAmount("300", in: app)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        XCTAssertEqual(rows.count, 2)
        let editedID = rows.element(boundBy: 0).identifier
        let originalID = rows.element(boundBy: 1).identifier
        XCTAssertNotEqual(editedID, originalID)
        let edited = app.buttons[editedID]
        let original = app.buttons[originalID]
        edited.tap()
        fill(app.textFields["food.name"], with: "Milk500ml", replacing: "Milk250ml")
        XCTAssertEqual(app.textFields["food.kcal"].value as? String, "150")
        app.buttons["food.save"].tap()
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        assertAmount("300", in: app)
        XCTAssertTrue(edited.label.contains("500ml") && original.label.contains("250ml"))
        edited.tap()
        fill(app.textFields["food.kcal"], with: "300", replacing: "150")
        app.buttons["food.save"].tap()
        assertAmount("450", in: app)
        XCTAssertTrue(original.label.contains("150") && edited.label.contains("300"))
        edited.tap()
        app.buttons["food.more"].tap()
        TestApp.selectDay("2026-12-17", in: app, context: "draft")
        app.buttons["food.save"].tap()
        assertAmount("300", in: app)
        XCTAssertTrue(app.buttons["day.date"].label.contains("昨天") && edited.exists && !original.exists)
        app.terminate()

        let reopened = TestApp.launch(id: run)
        defer { reopened.terminate() }
        assertAmount("150", in: reopened)
        XCTAssertTrue(reopened.buttons[originalID].exists && !reopened.buttons[editedID].exists)
        TestApp.selectDay("2026-12-17", in: reopened)
        assertAmount("300", in: reopened)
        XCTAssertTrue(reopened.buttons[editedID].label.contains("500ml") && !reopened.buttons[originalID].exists)
    }

    func testReturnToScrolledDay() throws {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.selectDay("2026-12-17", in: app)
        _ = addLongDay(in: app, name: "早餐面包")
        let list = app.scrollViews.firstMatch
        list.swipeUp()
        XCTAssertFalse(app.buttons["weight.open"].isHittable)
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        let item = try XCTUnwrap(rows.allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.minY >= list.frame.minY
        })
        let row = app.buttons[item.identifier]
        let beforeY = row.frame.minY
        TestApp.setGoal(in: app, target: "1800")
        XCTAssertEqual(row.frame.minY, beforeY, accuracy: 1)
        TestApp.selectStyle("arc", in: app)
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-17")
        XCTAssertTrue(row.isHittable)
        XCTAssertEqual(row.frame.minY, beforeY, accuracy: 1)
    }

    private func addLongDay(in app: XCUIApplication, name: String) -> XCUIElement {
        TestApp.addFood(in: app, name: name, kcal: "70")
        let firstRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 4))
        let oldest = app.buttons[firstRow.identifier]
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        app.textFields["entry.search"].typeText(String(name.prefix(2)))
        let add = app.buttons["添加" + name]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        for _ in 1..<20 {
            add.tap()
            TestApp.waitForSearch(in: app)
        }
        TestApp.closeEntry(in: app)
        assertAmount("1,400", in: app)
        return oldest
    }

    private func attachHome(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func fill(_ field: XCUIElement, with value: String, replacing previous: String = "") {
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        if !previous.isEmpty { XCTAssertEqual(field.value as? String, previous) }
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + value)
        XCTAssertEqual(field.value as? String, value)
    }

    private func assertEmptyDay(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        assertAmount("0", in: app, file: file, line: line)
        let message = app.staticTexts["这天还没有饮食记录"]
        XCTAssertTrue(message.waitForExistence(timeout: 4) && message.isHittable, file: file, line: line)
        XCTAssertEqual(message.frame.midX, app.frame.midX, accuracy: 1, file: file, line: line)
        XCTAssertFalse(app.staticTexts["饮食明细"].exists, file: file, line: line)
        let open = app.buttons["food.open"]
        XCTAssertTrue(open.isEnabled && open.isHittable, file: file, line: line)
    }

    private func assertAmount(_ expected: String, in app: XCUIApplication, id: String = "day.known",
                              file: StaticString = #filePath, line: UInt = #line) {
        TestApp.waitForAmount(expected, in: app.staticTexts[id], file: file, line: line)
    }
}
