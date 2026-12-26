import Foundation
import GRDB
import Observation
import Testing

@MainActor
struct FoodEntryModelTests {
    func waitForWrites(_ model: FoodEntryModel) async {
        while model.isSaving {
            await withCheckedContinuation { done in
                withObservationTracking {
                    _ = model.isSaving
                } onChange: {
                    done.resume()
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func latestInputWins() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let session = try LedgerSession(today: Day("2026-05-02")) { _, _ in throw CancellationError() }
        let (reads, requests) = AsyncStream<CheckedContinuation<ReuseResults, Error>>.makeStream()
        var iterator = reads.makeAsyncIterator()
        let original = "牛奶 500ml"
        let milk = try FoodSpec(name: "牛奶500ml", kcal: 300, category: .milk)
        let newest = ReuseResults(templates: [], history: [milk])
        var terms = [String]()
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue), search: { text in
            terms.append(text)
            return try await withCheckedThrowingContinuation { requests.yield($0) }
        }, save: { _ in throw CancellationError() }, rise: { _, _ in nil })

        model.setQuery(original)
        let first = Task { await model.reload() }
        let oldest = try #require(await iterator.next())
        model.setQuery("苹果")
        let second = Task { await model.reload() }
        let stale = try #require(await iterator.next())
        model.setQuery(original)
        let last = Task { await model.reload() }
        let current = try #require(await iterator.next())
        current.resume(returning: newest)
        await last.value
        stale.resume(throwing: CocoaError(.fileReadUnknown))
        await second.value
        #expect(model.readError == nil)
        oldest.resume(returning: ReuseResults(templates: [], history: []))
        await first.value
        #expect(terms == [original, "苹果", original])
        #expect(model.results == newest && model.readError == nil)

        model.setQuery("苹果")
        let refresh = Task { await model.reload() }
        let pending = try #require(await iterator.next())
        let before = model.revision
        model.invalidate()
        #expect(model.revision > before)
        pending.resume(throwing: CocoaError(.fileReadUnknown))
        await refresh.value
        #expect(model.readError == nil)

        let filtered = Task { await model.reload() }
        let delayed = try #require(await iterator.next())
        model.setQuery("")
        await model.reload()
        delayed.resume(returning: newest)
        await filtered.value
        #expect(model.query.isEmpty && model.results.history.isEmpty && model.readError == nil)

        requests.finish()
    }

    @Test(.timeLimit(.minutes(1))) func previousRoundCannotPublish() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let session = try LedgerSession(today: Day("2026-05-02")) { _, _ in throw CancellationError() }
        let (reads, requests) = AsyncStream<CheckedContinuation<ReuseResults, Error>>.makeStream()
        var iterator = reads.makeAsyncIterator()
        let milk = try FoodSpec(name: "牛奶", kcal: 300, category: .milk)
        let newest = ReuseResults(templates: [], history: [milk])
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue), search: { _ in
            try await withCheckedThrowingContinuation { requests.yield($0) }
        }, save: { _ in throw CancellationError() }, rise: { _, _ in nil })
        model.setQuery("牛奶")
        let previousRound = Task { await model.reload() }
        let expired = try #require(await iterator.next())
        session.finishEntry()
        session.beginEntry()
        expired.resume(returning: newest)
        await previousRound.value
        requests.finish()
        #expect(model.results.history.isEmpty && session.entryFlow !== model.flow)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true], [false, true])
    func sourceAndInputRevision(viaForm: Bool, clear: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let today = try Day("2026-05-02")
        let session = LedgerSession(today: today) { _, _ in throw CancellationError() }
        let (writes, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = writes.makeAsyncIterator()
        let original = "牛奶 500ml"
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            await withCheckedContinuation { gate in _ = signals.yield(gate) }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in nil })
        model.setQuery(original)
        model.flow.toggleContinuous()
        if viaForm {
            model.open(.new, searching: true)
            let form = try #require(model.flow.form)
            model.submit(form.draft, formID: form.id)
        } else {
            model.add(try FoodSpec(name: original, kcal: nil, category: nil), from: .history)
        }
        let gate = try #require(await starts.next())
        let expected = clear ? "" : original
        if !clear { model.setQuery("面包") }
        model.setQuery(expected)
        let before = model.revision
        gate.resume()
        await waitForWrites(model)
        signals.finish()
        #expect(model.query == expected && model.revision == before)
        #expect(model.readError == nil && session.revision == 1)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true], [false, true])
    func twoTapsOneForm(viaForm: Bool, continuous: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let day = try Day("2026-05-02")
        let session = LedgerSession(today: day) { _, _ in throw CancellationError() }
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        let (writes, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = writes.makeAsyncIterator()
        var attempts = 0
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            attempts += 1
            if attempts == 1 { await withCheckedContinuation { _ = signals.yield($0) } }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in
            if attempts == 1 { await withCheckedContinuation { _ = signals.yield($0) } }
            return nil
        })
        if continuous { model.flow.toggleContinuous() }
        model.setQuery("牛奶")
        if viaForm { model.open(.new, searching: true) }
        let formID = model.flow.form?.id ?? UUID()
        let draft = try milk.draft(on: day.adding(days: 1))
        if viaForm { model.submit(draft, formID: formID) } else { model.add(milk, from: .history) }
        #expect(model.busy == (viaForm ? .submit : .quick(.history, milk.historyID)))
        try attemptWhileSaving(model, milk: milk, draft: draft, id: formID)
        let gate = try #require(await starts.next())
        model.flow.toggleContinuous()
        session.finishEntry()
        #expect(session.entryDay == day && model.flow.continuous == continuous)
        gate.resume()
        let grading = try #require(await starts.next())
        try attemptWhileSaving(model, milk: milk, draft: draft, id: formID)
        grading.resume()
        await waitForWrites(model)
        signals.finish()
        model.submit(draft, formID: formID)
        #expect(!model.isSaving && attempts == 1 && session.revision == 1)
        #expect(session.writes.revision == 1 && session.writes.canExport)
        #expect(try await food.entries(on: day).count == 1)
        #expect(try await model.templates.list().isEmpty)
        #expect((session.entryFlow != nil) == continuous)
        if continuous {
            #expect(model.query == (viaForm ? "" : "牛奶"))
            model.add(milk, from: .template)
            await waitForWrites(model)
            #expect(attempts == 2 && session.revision == 2)
        }
    }

    private func attemptWhileSaving(_ model: FoodEntryModel, milk: FoodSpec, draft: FoodDraft, id: UUID) throws {
        model.add(milk, from: .history)
        model.add(try FoodSpec(name: "苹果", kcal: nil, category: nil), from: .template)
        model.open(.new, searching: false)
        model.flow.cancelForm(id: id)
        model.submit(draft, formID: id)
        model.addFavorite(draft, formID: id)
        model.promote(milk)
        #expect(model.isSaving)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func independentTemplate(cancel: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let day = try Day("2026-05-02")
        let session = LedgerSession(today: day) { _, _ in throw CancellationError() }
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search,
                                   save: { try await food.save($0, id: nil) }, rise: { _, _ in nil })
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        model.open(.prefill(.history, milk), focus: .kcal, searching: false)
        let form = try #require(model.flow.form)
        var draft = form.draft
        draft.kcalText = "-1"
        model.addFavorite(draft, formID: form.id)
        await waitForWrites(model)
        #expect(model.favoriteMessage != nil && session.writes.canExport)
        model.addFavorite(form.draft, formID: form.id)
        #expect(model.busy == .favorite)
        try attemptWhileSaving(model, milk: milk, draft: draft, id: form.id)
        draft.kcalText = "120"
        await waitForWrites(model)
        let revision = model.revision
        model.addFavorite(form.draft, formID: form.id)
        await waitForWrites(model)
        #expect(model.favoriteMessage == "该食物已在常用模板中" && model.revision == revision)
        #expect(session.writes.revision == 3 && session.revision == 0 && model.flow.form?.id == form.id)
        #expect(model.flow.notices.count == 0 && model.flow.notices.items.isEmpty)
        if cancel { model.flow.cancelForm(id: form.id) } else { model.submit(draft, formID: form.id) }
        await waitForWrites(model)
        #expect(try await food.entries(on: day).map(\.values.kcal) == (cancel ? [] : [120]))
        #expect(try await model.templates.list().map(\.spec) == [milk])
    }
}

extension FoodEntryModelTests {
    @Test(.timeLimit(.minutes(1))) func stableHistoryAcrossWritesAndTemplateChanges() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let day = try Day("2026-05-02")
        let small = try FoodSpec(name: "牛奶250ml", kcal: 150, category: .milk)
        let large = try FoodSpec(name: "牛奶500ml", kcal: nil, category: .milk)
        _ = try await FoodRepository(queue: queue, now: { 1 }).save(small.draft(on: day), id: nil)
        _ = try await FoodRepository(queue: queue, now: { 2 }).save(large.draft(on: day), id: nil)
        let food = FoodRepository(queue: queue)
        let session = LedgerSession(today: day) { _, _ in throw CancellationError() }
        var searches = 0
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue), search: { text in
            searches += 1
            return try await ReuseQuery(queue: queue).search(text)
        }, save: { try await food.save($0, id: nil) }, rise: { _, _ in nil })
        model.flow.toggleContinuous()
        model.setQuery(" 奶牛 ")
        await model.reload()
        #expect(!model.showsTemplates && model.results.history == [large, small])
        for _ in 0..<2 {
            model.add(try #require(model.results.history.last), from: .history)
            await waitForWrites(model)
            await model.reload()
            #expect(model.results.history == [large, small])
        }
        model.open(.prefill(.history, small), focus: .kcal, searching: false)
        let form = try #require(model.flow.form)
        var edited = form.draft
        edited.name = "牛奶新"
        edited.kcalText = "120"
        model.submit(edited, formID: form.id)
        await waitForWrites(model)
        await model.reload()
        #expect(model.query == " 奶牛 " && !model.flow.restoreFocus && model.results.history == [large, small])
        #expect(try await food.entries(on: day).compactMap(\.values.kcal).sorted() == [120, 150, 150, 150])
        try await changeTemplates(model, small: small, large: large)
        #expect(searches == 1)
        model.setQuery(" \t")
        await model.reload()
        #expect(model.showsTemplates && model.results.history.isEmpty)
        model.setQuery("奶牛")
        await model.reload()
        #expect(model.results.history.last == large && model.results.history.count == 3 && searches == 2)
        model.setQuery("没有匹配")
        await model.reload()
        #expect(!model.showsTemplates && model.results.history.isEmpty)
    }

    private func changeTemplates(_ model: FoodEntryModel, small: FoodSpec, large: FoodSpec) async throws {
        model.open(.prefill(.history, small), searching: true)
        let form = try #require(model.flow.form)
        model.addFavorite(form.draft, formID: form.id)
        await waitForWrites(model)
        model.flow.cancelForm(id: form.id)
        await model.reload()
        #expect(model.flow.restoreFocus && model.showsTemplates && model.results.history == [large])
        let template = try #require(model.results.templates.first)
        #expect(template.spec == small)
        _ = try await model.templates.save(large, id: template.id)
        model.invalidate()
        await model.reload()
        #expect(model.results.templates.map(\.spec) == [large] && model.results.history == [small])
        try await model.templates.delete(template.id)
        model.invalidate()
        await model.reload()
        #expect(model.results.templates.isEmpty && model.results.history == [large, small])
        model.promote(large)
        #expect(model.busy == .promote(large.historyID))
        model.add(small, from: .history)
        await waitForWrites(model)
        await model.reload()
        #expect(model.results.history == [small])
        try await model.templates.delete(try #require(model.results.templates.first?.id))
        model.invalidate()
    }
}

extension FoodEntryModelTests {
    @Test(.timeLimit(.minutes(1))) func midnightDuringDraftAndReentry() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let day = try Day("2026-05-02")
        let session = LedgerSession(today: day, load: days.load)
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        func makeEntry() -> FoodEntryModel {
            session.beginEntry()
            return FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                  search: ReuseQuery(queue: queue).search,
                                  save: { try await food.save($0, id: nil) }, rise: days.rise)
        }
        let model = makeEntry()
        model.flow.toggleContinuous()
        model.add(milk, from: .template)
        await waitForWrites(model)
        model.setQuery("牛奶")
        model.open(.prefill(.history, milk), searching: true)
        let form = try #require(model.flow.form)
        session.refreshToday(try Date("2026-05-03T00:00:00Z", strategy: .iso8601), zone: .gmt)
        model.submit(form.draft, formID: form.id)
        await waitForWrites(model)
        model.add(milk, from: .history)
        await waitForWrites(model)
        #expect(model.flow.notices.items.map(\.number) == [1, 2, 3])
        session.finishEntry()
        await session.reload()
        #expect(session.homeDay == day && session.snapshot?.entries.count == 3)
        #expect(session.snapshot?.summary.known == 450 && session.today != day)
        #expect(try await food.entries(on: session.today).isEmpty)
        let next = makeEntry()
        #expect(next.query.isEmpty && next.flow.form == nil && next.flow.notices.items.isEmpty)
        next.flow.toggleContinuous()
        next.add(milk, from: .history)
        await waitForWrites(next)
        #expect(next.flow.notices.items.map(\.number) == [1])
    }
}
