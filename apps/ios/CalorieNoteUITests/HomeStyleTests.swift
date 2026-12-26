import XCTest

@MainActor
final class HomeStyleTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testStyleChoiceAndPersistence() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        TestApp.openSettings(in: app)
        let open = app.buttons["style.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        XCTAssertEqual(open.value as? String, "餐盘圆环")
        let ring = app.buttons["style.ring"]
        let arc = app.buttons["style.arc"]
        for swipe in [false, true] {
            open.tap()
            XCTAssertTrue(ring.isSelected && !arc.isSelected)
            XCTAssertFalse(app.buttons["style.save"].exists)
            if swipe {
                TestApp.dragSheetDown(in: app, closeID: "style.cancel")
            } else {
                app.buttons["style.cancel"].tap()
            }
            XCTAssertTrue(arc.waitForNonExistence(timeout: 4))
            XCTAssertEqual(open.value as? String, "餐盘圆环")
        }
        open.tap()
        XCTAssertTrue(arc.waitForExistence(timeout: 4))
        capture("样式选择")
        arc.tap()
        XCTAssertTrue(arc.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["已保存首页样式"].exists)
        XCTAssertEqual(open.value as? String, "半弧刻度")
        TestApp.returnHome(in: app)
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.openSettings(in: app)
        XCTAssertEqual(open.value as? String, "半弧刻度")
        app.terminate()
        for (id, expected) in [(run, "半弧刻度"), (UUID(), "餐盘圆环")] {
            let next = TestApp.launch(id: id)
            TestApp.openSettings(in: next)
            XCTAssertEqual(next.buttons["style.open"].value as? String, expected)
            next.terminate()
        }
    }

    func testPreviewIsOnlyAnExample() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        checkExample(in: app, known: "0", choice: "arc")
        XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].exists)
        TestApp.setGoal(in: app, target: "1800")
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        TestApp.addFood(in: app, name: "待补", kcal: nil)
        checkExample(in: app, known: "150", choice: "ring", balance: "剩余 1,650 kcal")
        XCTAssertTrue(app.staticTexts["2 笔"].exists)
        XCTAssertEqual(app.staticTexts["day.balance"].value as? String, "减脂范围")
        TestApp.addFood(in: app, name: "晚餐", kcal: "1650")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '待补'")).firstMatch
        row.tap()
        let field = app.textFields["food.kcal"]
        field.tap()
        field.typeText("0")
        app.buttons["food.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        checkExample(in: app, known: "1,800", choice: "arc", balance: "剩余 0 kcal")
        TestApp.addFood(in: app, name: "加餐", kcal: "155")
        checkExample(in: app, known: "1,955", choice: "ring", balance: "超出 155 kcal")
        TestApp.selectDay("2026-12-17", in: app)
        TestApp.addFood(in: app, name: "早餐", kcal: "100")
        checkExample(in: app, known: "100", choice: "arc")
        XCTAssertTrue(app.staticTexts["未设热量目标"].exists)
    }

    private func checkExample(in app: XCUIApplication, known: String, choice: String, balance: String? = nil) {
        let date = app.buttons["day.date"].value as? String
        TestApp.openSettings(in: app)
        XCTAssertFalse(app.staticTexts["首页预览"].exists)
        let previews = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'preview.'"))
        XCTAssertFalse(previews.firstMatch.exists)
        let open = app.buttons["style.open"]
        let saved = open.value as? String
        open.tap()
        for key in ["ring", "arc"] {
            let card = app.buttons["style." + key]
            XCTAssertTrue(card.waitForExistence(timeout: 4))
            XCTAssertEqual(card.isSelected, card.label == saved)
            XCTAssertEqual(card.value as? String, "已摄入 1,560 kcal，剩余 640 kcal，减脂范围")
        }
        XCTAssertFalse(app.staticTexts["style.example"].exists || app.buttons["style.save"].exists)
        let card = app.buttons["style." + choice]
        let name = card.label
        card.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 4))
        XCTAssertEqual(open.value as? String, name)
        TestApp.returnHome(in: app)
        XCTAssertEqual(app.buttons["day.date"].value as? String, date)
        XCTAssertEqual(app.staticTexts["day.known"].label, known)
        if let balance {
            XCTAssertEqual(app.staticTexts["day.balance"].label, balance)
        } else {
            XCTAssertFalse(app.staticTexts["day.balance"].exists)
        }
    }

    func testBothStyles() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setGoal(in: app, target: "2200")
        let samples = [
            ("1", "1", "剩余 2,199 kcal", "减脂范围"),
            ("9", "10", "剩余 2,190 kcal", "减脂范围"),
            ("30", "40", "剩余 2,160 kcal", "减脂范围"),
            ("1520", "1,560", "剩余 640 kcal", "减脂范围"),
            ("639", "2,199", "剩余 1 kcal", "减脂范围"),
            ("1", "2,200", "剩余 0 kcal", "减脂范围"),
            ("1", "2,201", "超出 1 kcal", "平稳体重"),
            ("598", "2,799", "超出 599 kcal", "平稳体重"),
            ("1", "2,800", "超出 600 kcal", "热量超标")
        ]
        for (index, sample) in samples.enumerated() {
            let (kcal, total, balance, grade) = sample
            TestApp.addFood(in: app, name: "餐点\(index)", kcal: kcal)
            verifyBoth(in: app, next: index.isMultiple(of: 2) ? "arc" : "ring", known: total,
                       balance: balance, grade: grade)
        }
    }

    func testGoalAndMissingCalories() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setGoal(in: app, target: "1800")
        verifyBoth(in: app, next: "arc", known: "0", balance: "剩余 1,800 kcal")
        TestApp.addFood(in: app, name: "待补", kcal: nil)
        XCTAssertTrue(app.staticTexts["1 笔"].waitForExistence(timeout: 4))
        verifyBoth(in: app, next: "ring", known: "0", balance: "剩余 1,800 kcal", grade: "减脂范围")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch.tap()
        let field = app.textFields["food.kcal"]
        field.tap()
        field.typeText("0")
        app.buttons["food.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        verifyBoth(in: app, next: "arc", known: "0", balance: "剩余 1,800 kcal", grade: "减脂范围")
        TestApp.addFood(in: app, name: "新记录", kcal: nil)
        XCTAssertTrue(app.staticTexts["2 笔"].waitForExistence(timeout: 4))
        verifyBoth(in: app, next: "ring", known: "0", balance: "剩余 1,800 kcal", grade: "减脂范围")
        TestApp.openGoals(in: app)
        app.buttons["取消热量目标"].tap()
        app.buttons["确认取消"].tap()
        XCTAssertTrue(app.textFields["goal.default"].waitForNonExistence(timeout: 4))
        TestApp.returnHome(in: app)
        verifyBoth(in: app, next: "arc", known: "0", noGoal: true)
        TestApp.setGoal(in: app, target: "2200")
        TestApp.addFood(in: app, name: "聚餐", kcal: "2355")
        verifyBoth(in: app, next: "ring", known: "2,355", balance: "超出 155 kcal", grade: "平稳体重")
    }

    private func verifyBoth(in app: XCUIApplication, next: String, known: String, balance: String? = nil,
                            grade: String? = nil, noGoal: Bool = false) {
        for toggle in [false, true] {
            if toggle { TestApp.selectStyle(next, in: app) }
            let total = app.staticTexts["day.known"]
            TestApp.waitForAmount(known, in: total)
            XCTAssertFalse(app.staticTexts["day.limit"].exists)
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '目标 '")).firstMatch.exists)
            XCTAssertEqual(app.staticTexts["未设热量目标"].exists, noGoal)
            XCTAssertTrue(app.staticTexts["已摄入"].exists)
            XCTAssertEqual(total.value as? String, "kcal")
            XCTAssertFalse(app.staticTexts["已知热量"].exists)
            let missing = NSPredicate(format: "label CONTAINS '热量未填' OR label CONTAINS '未计入'")
            XCTAssertFalse(app.staticTexts.matching(missing).firstMatch.exists)
            let delta = app.staticTexts["day.balance"]
            if let balance {
                XCTAssertEqual(delta.label, balance)
                if (next == "arc") == toggle {
                    XCTAssertGreaterThan(total.frame.minY, delta.frame.maxY)
                } else {
                    XCTAssertLessThan(total.frame.midX, delta.frame.midX)
                }
            } else {
                XCTAssertFalse(delta.exists)
            }
            if balance != nil { XCTAssertEqual(delta.value as? String ?? "", grade ?? "") }
            let labels = ["✓ 达标", "↑ 轻微偏航", "! 特殊场景", "达标", "轻微偏航", "特殊场景",
                          "✓ 减脂范围", "↑ 平稳体重", "! 热量超标", "减脂范围", "平稳体重", "热量超标"]
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label IN %@", labels)).firstMatch.exists)
            capture(known + (grade ?? balance ?? "无目标") + ((next == "arc") == toggle ? "半弧" : "圆环"))
        }
    }
}

extension HomeStyleTests {
    func testLargeReadingsDoNotOverflow() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let maxKcal = String(Int64.max)
        TestApp.setGoal(in: app, target: maxKcal)
        TestApp.addFood(in: app, name: "边界值", kcal: maxKcal)
        app.buttons["food.open"].tap()
        app.textFields["entry.search"].typeText("边界")
        let add = app.buttons["添加边界值"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        TestApp.waitForHome(in: app)
        XCTAssertTrue(app.staticTexts["2 笔"].exists)
        for key in ["ring", "arc"] {
            if key == "arc" { TestApp.selectStyle(key, in: app) }
            XCTAssertEqual(app.staticTexts["day.known"].label, "18,446,744,073,709,551,614")
            XCTAssertEqual(app.staticTexts["day.balance"].label, "超出 9,223,372,036,854,775,807 kcal")
            XCTAssertFalse(app.staticTexts["day.limit"].exists)
            for id in ["day.known", "day.balance"] {
                let frame = app.staticTexts[id].frame
                XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX)
            }
            capture("长读数" + key)
        }
    }

    private func checkReadingOrder(in app: XCUIApplication) {
        let ids = ["day.known", "day.balance", "weight.open"]
        let items = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ids))
        let order = items.allElementsBoundByAccessibilityElement.map(\.identifier)
        XCTAssertEqual(order.count, ids.count)
        XCTAssertEqual(Set(order), Set(ids))
        XCTAssertEqual(order.last, "weight.open")
    }

    func testFiveMealsAndLargeText() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        TestApp.setGoal(in: app, target: "1800")
        for (name, kcal) in [("蓝莓一小盒", "90"), ("燕麦拿铁", "165"), ("牛油果鸡蛋全麦三明治加番茄和生菜", "430"),
                             ("糙米饭一碗", "230"), ("香煎三文鱼", "365")] {
            TestApp.addFood(in: app, name: name, kcal: kcal)
        }
        let weight = app.buttons["weight.open"]
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        let weightY = weight.frame.minY
        let mealY = first.frame.minY
        let normal = app.staticTexts["day.known"].frame.height
        checkReadingOrder(in: app)
        capture("圆环五笔")
        checkReuseList(in: app, title: "录入长名称")
        TestApp.selectStyle("arc", in: app)
        XCTAssertEqual(weight.frame.minY, weightY, accuracy: 1)
        XCTAssertEqual(first.frame.minY, mealY, accuracy: 1)
        XCTAssertTrue(first.label.contains("香煎三文鱼") && first.label.contains("365 kcal"))
        checkReadingOrder(in: app)
        capture("半弧五笔")
        TestApp.openSettings(in: app)
        XCTAssertEqual(app.buttons["style.open"].value as? String, "半弧刻度")
        XCTAssertFalse(app.staticTexts["preview.known"].exists || app.staticTexts["preview.balance"].exists)
        capture("其他设置")
        app.terminate()
        let large = TestApp.launch(id: run, largeText: true)
        defer { large.terminate() }
        let total = large.staticTexts["day.known"]
        XCTAssertTrue(total.waitForExistence(timeout: 4))
        XCTAssertGreaterThan(total.frame.height, normal)
        let top = large.buttons["weight.open"].frame.minY
        capture("半弧大字号")
        TestApp.selectStyle("ring", in: large)
        XCTAssertEqual(large.buttons["weight.open"].frame.minY, top, accuracy: 1)
        XCTAssertEqual(large.staticTexts["day.balance"].label, "剩余 520 kcal")
        capture("圆环大字号")
        checkReuseList(in: large, title: "录入大字号")
    }

    private func checkReuseList(in app: XCUIApplication, title: String) {
        app.buttons["food.open"].tap()
        app.textFields["entry.search"].typeText("牛油果")
        let add = app.buttons["添加牛油果鸡蛋全麦三明治加番茄和生菜"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        XCTAssertTrue(add.isHittable)
        XCTAssertEqual(add.value as? String, "430 kcal")
        capture(title)
        TestApp.closeEntry(in: app)
    }

    private func capture(_ title: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }
}
