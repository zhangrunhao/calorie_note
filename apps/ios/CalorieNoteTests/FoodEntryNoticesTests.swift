import Foundation
import GRDB
import Testing

@MainActor
struct FoodEntryNoticesTests {
    @Test func sameNameExpiresByID() throws {
        let notices = FoodEntryNotices()
        let egg = try FoodSpec(name: "鸡蛋", kcal: nil, category: nil)
        let source = FoodEntrySource.quick(.template, egg)
        notices.succeed(name: egg.name, source: source, level: nil)
        notices.succeed(name: egg.name, source: source, level: nil)
        let first = try #require(notices.items.first?.id)
        let second = try #require(notices.items.last?.id)
        #expect(first != second && notices.count == 2)
        notices.dismiss(id: first)
        notices.dismiss(id: first)
        #expect(notices.items.map(\.text) == ["已添加 · 鸡蛋 · 本次第 2 笔"])
        notices.dismiss(id: second)
        #expect(notices.items.isEmpty && notices.count == 2)
    }
}

extension FoodEntryModelTests {
    @Test(.timeLimit(.minutes(1))) func failedReuseThenForm() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let day = try Day("2026-05-02")
        let session = LedgerSession(today: day, load: days.load)
        var attempts = [String]()
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            attempts.append(draft.name)
            if attempts.count == 2 { throw CocoaError(.fileWriteOutOfSpace) }
            return try await food.save(draft, id: nil)
        }, rise: days.rise)
        let egg = try FoodSpec(name: "鸡蛋", kcal: 100, category: nil)
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        model.flow.toggleContinuous()
        model.add(egg, from: .template)
        await waitForWrites(model)
        model.add(milk, from: .history)
        model.add(egg, from: .template)
        await waitForWrites(model)
        model.setQuery("面包")
        model.open(.new, searching: false)
        let form = try #require(model.flow.form)
        model.submit(form.draft, formID: form.id)
        await waitForWrites(model)
        let notices = model.flow.notices
        #expect(notices.items.map(\.text) == ["已添加 · 鸡蛋 · 本次第 1 笔", "牛奶添加失败，请重试", "已添加 · 面包 · 本次第 2 笔"])
        #expect(model.flow.restoreFocus && model.query.isEmpty)
        let failed = try #require(notices.items.first { $0.failure != nil })
        guard case let .quick(group, spec) = failed.source else {
            Issue.record("Missing quick add")
            return
        }
        model.add(spec, from: group)
        await waitForWrites(model)
        #expect(attempts == ["鸡蛋", "牛奶", "面包", "牛奶"] && session.revision == 3)
        #expect(notices.items.last?.text == "已添加 · 牛奶 · 本次第 3 笔" && notices.count == 3)
        #expect(notices.items.contains { $0.id == failed.id })
        await session.reload()
        #expect(session.snapshot?.entries.count == 3 && session.snapshot?.summary.known == 250)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true]) func retryByPhase(viaForm: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let day = try Day("2026-05-02")
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        var attempts = 0
        var reads = 0
        var searches = 0
        let session = LedgerSession(today: day) { day, today in
            reads += 1
            if reads == 1 { throw CocoaError(.fileReadUnknown) }
            return try await days.load(day, today: today)
        }
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue), search: { text in
            searches += 1
            if searches == 1 { throw CocoaError(.fileReadUnknown) }
            return try await ReuseQuery(queue: queue).search(text)
        }, save: { draft in
            attempts += 1
            if attempts == 1 { throw CocoaError(.fileWriteOutOfSpace) }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in throw CocoaError(.fileReadUnknown) })
        model.flow.toggleContinuous()
        model.setQuery("奶")
        if viaForm { model.open(.prefill(.history, milk), searching: true) }
        let form = model.flow.form
        func submit() async {
            if let form { model.submit(form.draft, formID: form.id) } else { model.add(milk, from: .history) }
            await waitForWrites(model)
        }
        await submit()
        #expect(model.flow.form?.id == form?.id && model.query == "奶" && session.revision == 0)
        #expect(model.flow.notices.count == 0 && model.flow.notices.items.first?.failure != nil)
        await submit()
        await model.reload()
        await session.reload()
        #expect(model.readError != nil && session.readError != nil && session.revision == 1)
        await model.reload()
        await session.reload()
        #expect(model.readError == nil && session.readError == nil && model.results.history == [milk])
        #expect(model.flow.notices.count == 1 && model.flow.notices.items.count == 2)
        #expect(attempts == 2 && searches == 2 && reads == 2 && session.snapshot?.entries.count == 1)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func ordinaryRiseAfterNameOnly(hasPrior: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-02")
        try await days.changeGoal(.save(2200), today: today)
        if hasPrior { _ = try await food.save(.new(named: "茶", on: today), id: nil) }
        let session = LedgerSession(today: today, load: days.load)
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search,
                                   save: { try await food.save($0, id: nil) }, rise: days.rise)
        model.add(try FoodSpec(name: "聚餐", kcal: 2800, category: nil), from: .history)
        await waitForWrites(model)
        let expected = hasPrior ? "已添加 · 聚餐 · 热量超标" : "已添加 · 聚餐"
        #expect(session.entryFlow == nil && session.homeNotices.map(\.text) == [expected])
    }

    @Test(.timeLimit(.minutes(1))) func risesAndHomeHandoff() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-02")
        let yesterday = try today.adding(days: -1)
        try await queue.write { database in
            try database.execute(sql: "INSERT INTO calorie_rules VALUES ('2026-05-02',2200,600,1,1)")
            try database.execute(sql: "INSERT INTO calorie_rules VALUES ('2026-05-01',100,100,1,1)")
        }
        let initial = try FoodSpec(name: "聚餐", kcal: 2200, category: nil)
        _ = try await food.save(initial.draft(on: today), id: nil)
        let session = LedgerSession(today: today, load: days.load)
        func makeEntry() -> FoodEntryModel {
            FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                           search: ReuseQuery(queue: queue).search,
                           save: { try await food.save($0, id: nil) }, rise: days.rise)
        }
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        let bread = try FoodSpec(name: "面包", kcal: 300, category: nil)
        let model = makeEntry()
        model.flow.toggleContinuous()
        for spec in [milk, milk, bread] {
            model.add(spec, from: .history)
            await waitForWrites(model)
        }
        #expect(model.flow.notices.items.map(\.level) == [.yellow, nil, .red])
        #expect(model.flow.notices.items.first?.text.hasSuffix("平稳体重") == true)
        #expect(model.flow.notices.items.last?.text.hasSuffix("热量超标") == true)
        model.open(.prefill(.template, milk), searching: true)
        let form = try #require(model.flow.form)
        model.flow.toggleContinuous()
        model.submit(form.draft, formID: form.id)
        await waitForWrites(model)
        #expect(session.entryFlow == nil && session.homeNotices.map(\.text) == ["已添加 · 牛奶"])
        let id = try #require(session.homeNotices.first?.id)
        session.select(yesterday)
        let next = makeEntry()
        #expect(!next.flow.continuous && next.query.isEmpty && next.flow.notices.count == 0)
        model.add(bread, from: .history)
        next.add(bread, from: .template)
        await waitForWrites(next)
        session.dismissHomeNotice(id: id)
        #expect(session.homeNotices.map(\.text) == ["已添加 · 面包"] && session.homeDay == yesterday)
        #expect(try await food.entries(on: yesterday).count == 1)
        #expect(try await food.entries(on: today).count == 5)
    }
}

extension FoodEntryModelTests {
    @Test(.timeLimit(.minutes(1))) func ordinarySuccessCarriesOnlyLiveFailuresHome() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let day = try Day("2026-05-02")
        let session = LedgerSession(today: day) { _, _ in throw CancellationError() }
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        let bread = try FoodSpec(name: "面包", kcal: 300, category: nil)
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            if draft.name == milk.name { throw CocoaError(.fileWriteOutOfSpace) }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in nil })
        model.flow.toggleContinuous()
        let notices = model.flow.notices
        notices.fail(draft: milk.draft(on: day), source: .quick(.history, milk), error: CancellationError(),
                     candidates: model.results, now: .now - .seconds(5))
        model.add(bread, from: .template)
        await waitForWrites(model)
        model.add(milk, from: .history)
        await waitForWrites(model)
        let failed = try #require(notices.items.last)
        model.flow.toggleContinuous()
        model.add(bread, from: .template)
        await waitForWrites(model)
        #expect(session.entryFlow == nil && session.homeNotices.map(\.text) == ["牛奶添加失败，请重试", "已添加 · 面包"])
        #expect(session.homeNotices.first?.id == failed.id)
        #expect(session.homeNotices.first?.deadline == failed.deadline)
        #expect(notices.count == 1 && session.currentEntry().notices.count == 0)
    }

    @Test(.timeLimit(.minutes(1))) func failureUsesSameNameCandidatesAtTap() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let session = LedgerSession(today: try Day("2026-05-02")) { _, _ in throw CancellationError() }
        let missing = try FoodSpec(name: "牛奶", kcal: nil, category: nil)
        let zero = try FoodSpec(name: "牛奶", kcal: 0, category: .milk)
        let drink = try FoodSpec(name: "牛奶", kcal: 0, category: .drink)
        let template = FoodTemplate(id: UUID(), spec: missing, addedOrder: 1, createdAt: 1, updatedAt: 1)
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue), search: { _ in
            ReuseResults(templates: [template], history: [zero, drink])
        }, save: { _ in throw CocoaError(.fileWriteOutOfSpace) }, rise: { _, _ in nil })
        for spec in [missing, zero, drink] {
            model.setQuery("奶")
            await model.reload()
            model.add(spec, from: spec == missing ? .template : .history)
            model.setQuery("")
            await waitForWrites(model)
        }
        #expect(model.flow.notices.items.map(\.text) == [
            "牛奶（热量未填 · 未分类）添加失败，请重试", "牛奶（0 kcal · 牛奶）添加失败，请重试", "牛奶（0 kcal · 饮料）添加失败，请重试"
        ])
    }
}
