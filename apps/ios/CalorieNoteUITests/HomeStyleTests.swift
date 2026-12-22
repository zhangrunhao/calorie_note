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
            arc.tap()
            XCTAssertTrue(!ring.isSelected && arc.isSelected)
            if swipe {
                let top = app.coordinate(withNormalizedOffset: .zero)
                let start = top.withOffset(CGVector(dx: app.frame.midX, dy: app.buttons["style.cancel"].frame.minY - 8))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
                start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
            } else {
                app.buttons["style.cancel"].tap()
            }
            XCTAssertTrue(arc.waitForNonExistence(timeout: 4))
            XCTAssertEqual(open.value as? String, "餐盘圆环")
        }
        open.tap()
        arc.tap()
        capture("样式选择")
        app.buttons["style.save"].tap()
        XCTAssertTrue(app.staticTexts["已保存首页样式"].waitForExistence(timeout: 4))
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
        checkExample(in: app, known: "—", choice: "arc")
        XCTAssertTrue(app.staticTexts["这天还没有饮食记录"].exists)
        TestApp.setDefaultGoal(in: app, target: "1800", delta: "400")
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        TestApp.addFood(in: app, name: "待补", kcal: nil)
        checkExample(in: app, known: "150", choice: "ring")
        XCTAssertTrue(app.staticTexts["2 笔"].exists)
        XCTAssertFalse(app.staticTexts["day.balance"].exists)
        TestApp.addFood(in: app, name: "晚餐", kcal: "1650")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '待补'")).firstMatch
        row.tap()
        let field = app.textFields["food.kcal"]
        field.tap()
        field.typeText("0")
        app.buttons["food.save"].tap()
        TestApp.openSettings(in: app)
        XCTAssertEqual(app.staticTexts["preview.balance"].label, "剩余 0 kcal")
        app.buttons["style.open"].tap()
        for key in ["ring", "arc"] {
            let card = app.buttons["style." + key]
            XCTAssertTrue((card.value as? String ?? "").contains("剩余 0 kcal"))
        }
        XCTAssertFalse(app.staticTexts["style.example"].exists)
    }

    private func checkExample(in app: XCUIApplication, known: String, choice: String) {
        TestApp.openSettings(in: app)
        let actual = app.staticTexts["preview.known"]
        XCTAssertEqual(actual.label, known)
        let open = app.buttons["style.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        open.tap()
        let example = app.staticTexts["style.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 4))
        let card = app.buttons["style." + choice]
        XCTAssertTrue((card.value as? String ?? "").contains("剩余 520 kcal"))
        card.tap()
        app.buttons["style.save"].tap()
        XCTAssertTrue(example.waitForNonExistence(timeout: 4))
        XCTAssertEqual(actual.label, known)
        XCTAssertFalse(app.staticTexts["preview.balance"].exists)
        TestApp.returnHome(in: app)
        XCTAssertEqual(app.staticTexts["day.known"].label, known)
    }

    func testBothStyles() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.setDefaultGoal(in: app, target: "1800", delta: "400")
        for (index, kcal) in ["1280", "520", "180", "220"].enumerated() {
            TestApp.addFood(in: app, name: "餐点\(index)", kcal: kcal)
            let totals = ["1,280", "1,800", "1,980", "2,200"]
            let balances = ["剩余 520 kcal", "剩余 0 kcal", "超出 180 kcal", "超出 400 kcal"]
            let grades = ["✓ 达标", "✓ 达标", "↑ 轻微偏航", "! 特殊场景"]
            verifyBoth(in: app, next: index.isMultiple(of: 2) ? "arc" : "ring", known: totals[index],
                       balance: balances[index], grade: grades[index])
        }
    }

    func testSingleGoalAndMissingCalories() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        setSingleGoal("1800", in: app)
        verifyBoth(in: app, next: "arc", known: "—")
        TestApp.addFood(in: app, name: "待补", kcal: nil)
        verifyBoth(in: app, next: "ring", known: "—", missing: true)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'")).firstMatch.tap()
        let field = app.textFields["food.kcal"]
        field.tap()
        field.typeText("0")
        app.buttons["food.save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 4))
        verifyBoth(in: app, next: "arc", known: "0", balance: "剩余 1,800 kcal")
        TestApp.addFood(in: app, name: "新记录", kcal: nil)
        verifyBoth(in: app, next: "ring", known: "0", missing: true)
        setSingleGoal(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4), in: app)
        verifyBoth(in: app, next: "arc", known: "0", missing: true, limit: "未设热量目标")
    }

    private func setSingleGoal(_ input: String, in app: XCUIApplication) {
        TestApp.openDetails(in: app)
        let target = app.textFields["day.target"]
        target.tap()
        target.typeText(input)
        app.buttons["settings.save"].tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 4))
    }

    private func verifyBoth(in app: XCUIApplication, next: String, known: String, balance: String? = nil,
                            grade: String? = nil, missing: Bool = false, limit: String = "目标 1,800 kcal") {
        for toggle in [false, true] {
            if toggle { TestApp.selectStyle(next, in: app) }
            let total = app.staticTexts["day.known"]
            XCTAssertTrue(total.waitForExistence(timeout: 4))
            XCTAssertEqual(total.label, known)
            XCTAssertEqual(app.staticTexts["day.limit"].label, limit)
            XCTAssertEqual(app.staticTexts["1 笔热量未填，未计入"].exists, missing)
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
            for label in ["✓ 达标", "↑ 轻微偏航", "! 特殊场景"] {
                XCTAssertEqual(app.staticTexts[label].exists, label == grade)
            }
        }
    }

    func testLargeReadingsDoNotOverflow() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let maxKcal = String(Int64.max)
        TestApp.setDefaultGoal(in: app, target: maxKcal, delta: "400")
        TestApp.addFood(in: app, name: "边界值", kcal: maxKcal)
        app.buttons["food.open"].tap()
        app.buttons["添加边界值"].tap()
        TestApp.closeEntry(in: app)
        for key in ["ring", "arc"] {
            if key == "arc" { TestApp.selectStyle(key, in: app) }
            XCTAssertEqual(app.staticTexts["day.known"].label, "18,446,744,073,709,551,614")
            XCTAssertEqual(app.staticTexts["day.balance"].label, "超出 9,223,372,036,854,775,807 kcal")
            XCTAssertEqual(app.staticTexts["day.limit"].label, "目标 9,223,372,036,854,775,807 kcal")
            capture("长读数" + key)
        }
    }

    private func checkReadingOrder(in app: XCUIApplication) {
        let ids = ["day.known", "day.balance", "day.limit", "weight.open"]
        let items = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ids))
        let order = items.allElementsBoundByAccessibilityElement.map(\.identifier)
        XCTAssertEqual(order.count, ids.count)
        XCTAssertEqual(Set(order), Set(ids))
        XCTAssertEqual(order.last, "weight.open")
    }

    func testFiveMealsAndLargeText() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        TestApp.setDefaultGoal(in: app, target: "1800", delta: "400")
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
        XCTAssertEqual(app.staticTexts["preview.known"].label, "1,280")
        XCTAssertEqual(app.staticTexts["preview.balance"].label, "剩余 520 kcal")
        capture("设置预览")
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
