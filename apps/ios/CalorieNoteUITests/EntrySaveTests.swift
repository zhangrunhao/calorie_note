import XCTest

@MainActor
final class EntrySaveTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testHistoryPositionAndPrefill() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "牛奶250ml", kcal: "150")
        TestApp.addFood(in: app, name: "牛奶500ml", kcal: "300")
        TestApp.selectDay("2026-12-17", in: app)
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        let search = app.textFields["entry.search"]
        search.typeText(" ")
        XCTAssertFalse(app.staticTexts["历史记录"].exists)
        search.typeText("奶")
        XCTAssertFalse(app.buttons["管理"].exists)
        let small = app.buttons["添加牛奶250ml"]
        let large = app.buttons["添加牛奶500ml"]
        let position = small.frame
        XCTAssertGreaterThan(position.minY, large.frame.minY)
        for _ in 0..<2 {
            small.tap()
            TestApp.waitForSearch(in: app)
            XCTAssertEqual(small.frame, position)
        }
        app.buttons["entry.clear"].tap()
        XCTAssertFalse(small.exists)
        search.typeText("奶")
        XCTAssertLessThan(small.frame.minY, large.frame.minY)
        TestApp.dragVisibleResults(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        app.buttons.matching(identifier: "history.kcal").firstMatch.tap()
        let kcal = app.textFields["food.kcal"]
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        capture("预填热量与数字键盘")
        kcal.typeText("120")
        XCTAssertEqual(kcal.value as? String, "120")
        app.buttons["food.save"].tap()
        TestApp.waitForSearch(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "奶")
        XCTAssertEqual(app.buttons.matching(identifier: "history.kcal").count, 2)
        app.buttons.matching(identifier: "history.name").firstMatch.tap()
        TestApp.setContinuous(false, in: app)
        XCTAssertEqual(app.buttons["food.save"].label, "提交")
        app.buttons["food.save"].tap()
        TestApp.waitForHome(in: app)
        TestApp.waitForAmount("570", in: app.staticTexts["day.known"])
        TestApp.selectDay("2026-12-18", in: app)
        TestApp.waitForAmount("450", in: app.staticTexts["day.known"])
    }

    private func capture(_ title: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }
}

extension EntrySaveTests {
    func testModeSwitchAndStackedNotices() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        app.textFields["entry.search"].typeText("蛋")
        app.buttons["food.newName"].tap()
        TestApp.setContinuous(in: app)
        app.textFields["food.name"].typeText("饼")
        app.textFields["food.kcal"].tap()
        app.textFields["food.kcal"].typeText("75")
        app.buttons["food.favorite"].tap()
        XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["food.save"].label, "提交并继续")
        app.buttons["food.save"].tap()
        TestApp.waitForSearch(in: app)
        XCTAssertFalse(app.buttons["entry.clear"].exists)
        XCTAssertTrue(app.buttons["entry.continuous"].isSelected)
        let first = app.staticTexts["已添加 · 蛋饼 · 本次第 1 笔"]
        let second = app.staticTexts["已添加 · 蛋饼 · 本次第 2 笔"]
        let add = app.buttons["添加蛋饼"]
        let before = add.frame
        let firstY = first.frame.midY
        add.tap()
        TestApp.waitForSearch(in: app)
        capture("连续同名提示上推")
        XCTAssertLessThan(first.frame.midY, firstY)
        XCTAssertLessThan(first.frame.maxY, second.frame.minY)
        XCTAssertLessThan(second.frame.maxY, app.keyboards.firstMatch.frame.minY)
        XCTAssertEqual(before, add.frame)
        XCTAssertTrue(first.waitForNonExistence(timeout: 6))
        XCTAssertTrue(second.waitForNonExistence(timeout: 5))
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.staticTexts["2 笔"].exists)
        app.buttons["food.open"].tap()
        XCTAssertFalse(app.buttons["entry.continuous"].isSelected)
        TestApp.closeEntry(in: app)
        TestApp.selectDay("2026-12-17", in: app)
        app.buttons["food.open"].tap()
        app.buttons["添加蛋饼"].tap()
        TestApp.waitForHome(in: app)
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-17")
        XCTAssertTrue(app.staticTexts["1 笔"].exists)
        XCTAssertEqual(app.staticTexts["day.known"].label, "75")
    }

    func testSameQueryResetsOnlyAfterFirstRowSubmission() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        TestApp.selectDay("2026-12-17", in: app)
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.typeText("牛奶")
        app.buttons["food.new"].tap()
        app.buttons["food.favorite"].tap()
        XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        TestApp.setContinuous(in: app)
        app.buttons["template.add"].tap()
        TestApp.waitForSearch(in: app)
        XCTAssertEqual(search.value as? String, "牛奶")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        TestApp.dragVisibleResults(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        app.buttons["history.kcal"].tap()
        app.textFields["food.kcal"].typeText("120")
        app.buttons["food.save"].tap()
        TestApp.waitForSearch(in: app)
        XCTAssertEqual(search.value as? String, "牛奶")
        // The search field can be hittable before the outgoing number pad finishes dismissing.
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        app.buttons["food.newName"].tap()
        app.buttons["food.save"].tap()
        TestApp.waitForSearch(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["entry.clear"].exists || app.buttons["history.name"].exists)
        XCTAssertTrue(app.buttons["template.name"].isHittable && app.buttons["food.new"].isHittable)
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.staticTexts["3 笔"].exists)
        XCTAssertEqual(app.staticTexts["day.known"].label, "120")
    }

    func testFailureBetweenSuccesses() {
        let app = TestApp.launch(id: UUID(), failOnce: "牛奶")
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        for name in ["鸡蛋", "牛奶", "面包"] {
            app.buttons["food.new"].tap()
            app.textFields["food.name"].typeText(name)
            app.buttons["food.favorite"].tap()
            XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 3))
            app.navigationBars.buttons.firstMatch.tap()
        }
        for name in ["鸡蛋", "牛奶", "面包"] {
            app.buttons["添加" + name].tap()
            TestApp.waitForSearch(in: app)
        }
        capture("失败夹在两次成功之间")
        let failure = app.staticTexts["牛奶添加失败，请重试"]
        XCTAssertLessThan(app.staticTexts["已添加 · 鸡蛋 · 本次第 1 笔"].frame.maxY, failure.frame.minY)
        XCTAssertLessThan(failure.frame.maxY, app.staticTexts["已添加 · 面包 · 本次第 2 笔"].frame.minY)
        app.buttons["添加牛奶"].tap()
        XCTAssertTrue(app.staticTexts["已添加 · 牛奶 · 本次第 3 笔"].exists)
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.staticTexts["3 笔"].exists)
    }

    func testSlowFormAndQuickSave() {
        let app = TestApp.launch(id: UUID(), slowEntry: true, failOnce: "茶")
        defer { app.terminate() }
        for continuous in [false, true] {
            app.buttons["food.open"].tap()
            TestApp.setContinuous(continuous, in: app)
            if !continuous {
                app.buttons["food.new"].tap()
                app.textFields["food.name"].typeText("水")
                app.buttons["food.favorite"].tap()
                XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 4))
                app.navigationBars.buttons.firstMatch.tap()
            }
            app.buttons["food.new"].tap()
            app.textFields["food.name"].typeText("茶")
            let save = app.buttons["food.save"]
            if !continuous {
                app.buttons["food.favorite"].tap()
                XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 4))
                save.tap()
                XCTAssertTrue(app.staticTexts["茶添加失败，请重试"].waitForExistence(timeout: 10))
                XCTAssertTrue(save.isEnabled && app.buttons["food.favorite"].isEnabled)
                XCTAssertEqual(app.textFields["food.name"].value as? String, "茶")
            }
            checkBusy(save, in: app)
            if !continuous {
                TestApp.waitForHome(in: app)
                app.buttons["food.open"].tap()
            }
            TestApp.waitForSearch(in: app)
            checkBusy(app.buttons["添加茶"], in: app)
            if continuous {
                TestApp.waitForSearch(in: app)
                TestApp.swipeBack(in: app)
            }
            TestApp.waitForHome(in: app)
            XCTAssertTrue(app.staticTexts[continuous ? "4 笔" : "2 笔"].exists)
        }
    }

    private func checkBusy(_ button: XCUIElement, in app: XCUIApplication) {
        let position = button.frame
        button.tap()
        let mode = app.buttons["entry.continuous"]
        XCTAssertFalse(mode.isEnabled || button.isEnabled)
        XCTAssertEqual(button.frame, position)
        XCTAssertEqual(button.value as? String, "保存中")
        capture("保存中原位加载")
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let other = button.identifier == "food.save" ? app.buttons["food.favorite"] : app.buttons["添加水"]
        XCTAssertFalse(other.isEnabled)
        other.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        TestApp.swipeBack(in: app)
        XCTAssertTrue(button.exists && !mode.isEnabled)
        if mode.isSelected {
            XCTAssertTrue(mode.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        } else {
            XCTAssertTrue(mode.waitForNonExistence(timeout: 8))
        }
    }
}

extension EntrySaveTests {
    func testCancelAndSubmitEditedHistoryOnAnotherDay() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food.row.'"))
        let source = rows.firstMatch.identifier
        TestApp.selectDay("2026-12-17", in: app)
        app.buttons["food.open"].tap()
        let search = app.textFields["entry.search"]
        search.typeText("奶")
        TestApp.dragVisibleResults(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        let history = app.buttons["history.kcal"]
        let position = history.frame
        let kcal = app.textFields["food.kcal"]
        history.tap()
        XCTAssertEqual(kcal.value as? String, "150")
        kcal.typeText("90")
        TestApp.swipeBack(in: app, cancel: true)
        XCTAssertEqual(kcal.value as? String, "90")
        TestApp.swipeBack(in: app)
        TestApp.waitForSearch(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "奶")
        XCTAssertEqual(history.frame, position)
        history.tap()
        XCTAssertEqual(kcal.value as? String, "150")
        kcal.typeText("120")
        XCTAssertEqual(kcal.value as? String, "120")
        app.buttons["food.save"].tap()
        TestApp.waitForHome(in: app)
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-17")
        TestApp.waitForAmount("120", in: app.staticTexts["day.known"])
        XCTAssertEqual(rows.count, 1)
        XCTAssertNotEqual(rows.firstMatch.identifier, source)
        XCTAssertTrue(rows.firstMatch.label.contains("牛奶"))
        TestApp.selectDay("2026-12-18", in: app)
        TestApp.waitForAmount("150", in: app.staticTexts["day.known"])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.firstMatch.identifier, source)
        XCTAssertTrue(rows.firstMatch.label.contains("牛奶"))
    }

    func testRelaunchAndNewLedgerDiscardUnfinishedRound() {
        let run = UUID()
        let app = TestApp.launch(id: run)
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        app.buttons["food.new"].tap()
        app.textFields["food.name"].typeText("早餐")
        app.buttons["food.save"].tap()
        TestApp.waitForSearch(in: app)
        XCTAssertTrue(app.staticTexts["已添加 · 早餐 · 本次第 1 笔"].exists)
        app.textFields["entry.search"].typeText("未提交")
        app.buttons["food.new"].tap()
        XCTAssertEqual(app.textFields["food.name"].value as? String, "未提交")
        app.terminate()

        for id in [run, UUID()] {
            let next = TestApp.launch(id: id)
            TestApp.waitForHome(in: next)
            XCTAssertTrue(next.staticTexts[id == run ? "1 笔" : "这天还没有饮食记录"].exists)
            XCTAssertFalse(next.staticTexts["entry.notice"].exists)
            next.buttons["food.open"].tap()
            TestApp.waitForSearch(in: next)
            XCTAssertFalse(next.buttons["entry.continuous"].isSelected)
            XCTAssertFalse(next.buttons["entry.clear"].exists || next.staticTexts["entry.notice"].exists)
            TestApp.setContinuous(in: next)
            next.buttons["food.new"].tap()
            XCTAssertFalse(next.buttons["food.save"].isEnabled)
            next.textFields["food.name"].typeText("午餐")
            next.buttons["food.save"].tap()
            TestApp.waitForSearch(in: next)
            XCTAssertTrue(next.staticTexts["已添加 · 午餐 · 本次第 1 笔"].exists)
            next.terminate()
        }
    }
}

extension EntrySaveTests {
    func testPromoteScrolledHistoryKeepsNeighborAndCount() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        for number in 1...16 {
            app.buttons["food.new"].tap()
            app.textFields["food.name"].typeText("样本\(number)")
            if number == 16 {
                app.buttons["food.favorite"].tap()
                XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 4))
            }
            app.buttons["food.save"].tap()
            TestApp.waitForSearch(in: app)
        }
        let search = app.textFields["entry.search"]
        search.typeText("样本\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        app.scrollViews["entry.results"].swipeUp()
        let neighbor = app.buttons["添加样本1"]
        XCTAssertTrue(neighbor.isHittable)
        XCTAssertFalse(app.buttons["food.new"].isHittable)
        let position = neighbor.frame
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'history.name' AND label == '样本2'"))
        row.firstMatch.tap()
        app.buttons["food.favorite"].tap()
        XCTAssertTrue(app.staticTexts["food.favoriteNotice"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        TestApp.waitForSearch(in: app)
        XCTAssertEqual(search.value as? String, "样本")
        XCTAssertFalse(app.keyboards.firstMatch.exists || row.firstMatch.exists)
        XCTAssertEqual(neighbor.frame, position)
        neighbor.tap()
        TestApp.waitForSearch(in: app)
        XCTAssertTrue(app.staticTexts["已添加 · 样本1 · 本次第 17 笔"].exists)
        app.buttons["entry.clear"].tap()
        XCTAssertEqual(app.buttons["添加样本2"].identifier, "template.add")
        TestApp.closeEntry(in: app)
        XCTAssertTrue(app.staticTexts["17 笔"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["day.known"].label, "0")
    }
}

extension EntrySaveTests {
    func testPromotionAndQuickAddStackIndependently() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "牛奶", kcal: "150")
        app.buttons["food.open"].tap()
        TestApp.setContinuous(in: app)
        app.textFields["entry.search"].typeText("奶\n")
        app.buttons["history.name"].press(forDuration: 1)
        app.buttons["加入常用"].tap()
        let favorite = app.staticTexts["已加入常用，未修改饮食记录"]
        XCTAssertTrue(favorite.exists || favorite.waitForExistence(timeout: 3))
        app.buttons["template.add"].tap()
        let added = app.staticTexts["已添加 · 牛奶 · 本次第 1 笔"]
        XCTAssertTrue(added.exists || added.waitForExistence(timeout: 3))
        XCTAssertLessThan(favorite.frame.maxY, added.frame.minY)
        XCTAssertTrue(favorite.waitForNonExistence(timeout: 4))
        XCTAssertTrue(added.exists)
        XCTAssertTrue(added.waitForNonExistence(timeout: 5))
    }
}
