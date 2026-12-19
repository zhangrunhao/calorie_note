import Foundation
import GRDB
import Observation
import Testing

@MainActor
struct FoodEntryModelTests {
    private func waitForWrites(_ model: FoodEntryModel) async {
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
        let food = FoodRepository(queue: queue)
        let today = try Day("2026-05-02")
        let session = LedgerSession(today: today) { _, _ in throw CancellationError() }
        let (reads, requests) = AsyncStream<CheckedContinuation<ReuseResults, Error>>.makeStream()
        var iterator = reads.makeAsyncIterator()
        let (writes, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = writes.makeAsyncIterator()
        let original = "牛奶 500ml"
        let milk = try FoodSpec(name: "牛奶", portion: "500ml", kcal: 300, category: .milk)
        let newest = ReuseResults(templates: [], history: [milk])
        var terms = [String]()
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue), search: { text in
            terms.append(text)
            return try await withCheckedThrowingContinuation { requests.yield($0) }
        }, save: { draft in
            await withCheckedContinuation { gate in _ = signals.yield(gate) }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in nil })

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

        let refresh = Task { await model.reload() }
        let pending = try #require(await iterator.next())
        let before = model.revision
        model.invalidate()
        #expect(model.revision > before)
        pending.resume(throwing: CocoaError(.fileReadUnknown))
        await refresh.value
        requests.finish()
        #expect(model.readError == nil)

        model.enqueue(milk.draft(on: today))
        let gate = try #require(await starts.next())
        model.setQuery("")
        model.setQuery(original)
        let revision = model.revision
        gate.resume()
        await waitForWrites(model)
        signals.finish()
        #expect(model.query == "牛奶 500ml")
        #expect(model.revision > revision && session.revision == 1)
    }

    @Test(.timeLimit(.minutes(1))) func twoTapsOneForm() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let today = try Day("2026-05-02")
        let yesterday = try today.adding(days: -1)
        let session = LedgerSession(today: today) { _, _ in throw CancellationError() }
        session.beginEntry()
        let milk = try FoodSpec(name: "牛奶", portion: "250ml", kcal: 150, category: .milk)
        let (writes, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = writes.makeAsyncIterator()
        var days = [Day]()
        var rises = 0
        var formWrites = 0
        var commits = 0
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            let first: Bool
            if draft.kcalText == "150" {
                #expect(days.count == rises)
                first = days.isEmpty
                days.append(draft.day)
            } else {
                first = formWrites == 0
                formWrites += 1
            }
            if first {
                await withCheckedContinuation { gate in _ = signals.yield(gate) }
            }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in
            if rises == 0 {
                await withCheckedContinuation { gate in _ = signals.yield(gate) }
            }
            rises += 1
            return nil
        })

        model.enqueue(milk.draft(on: session.selectedDay))
        model.enqueue(milk.draft(on: session.selectedDay))
        #expect(model.isSaving)
        let first = try #require(await starts.next())
        session.select(yesterday)
        model.setQuery("苹果")
        first.resume()
        let grading = try #require(await starts.next())
        #expect(days == [today] && model.isSaving)
        grading.resume()
        await waitForWrites(model)
        #expect(model.query == "苹果")
        #expect(days == [today, today] && session.selectedDay == yesterday)
        #expect(rises == 2 && session.revision == 3)

        let submission = model.formSubmission()
        var adjusted = milk.draft(on: today)
        adjusted.kcalText = "300"
        let change = FoodChange.save(adjusted, id: nil)
        func committed(_ day: Day?) {
            commits += 1
            session.didWrite(on: day)
        }
        let saving = Task { await submission.submit(change, onCommitted: committed) }
        let gate = try #require(await starts.next())
        await submission.submit(change, onCommitted: committed)
        gate.resume()
        await saving.value
        signals.finish()
        await submission.submit(change, onCommitted: committed)
        #expect(formWrites == 1 && commits == 1)
        #expect(rises == 3 && session.selectedDay == today && session.revision == 4)
        let invalid = model.formSubmission()
        await invalid.submit(.delete(UUID()), onCommitted: committed)
        #expect(invalid.writeError != nil)
        await invalid.submit(.save(adjusted, id: UUID()), onCommitted: committed)
        #expect(invalid.writeError != nil && formWrites == 1 && commits == 1)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [1, 2])
    func queuedQuickFailure(failedAttempt: Int) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-02")
        let session = LedgerSession(today: today, load: days.load)
        let (writes, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = writes.makeAsyncIterator()
        var attempts = 0
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            attempts += 1
            if attempts == 1 {
                await withCheckedContinuation { gate in _ = signals.yield(gate) }
            }
            if attempts == failedAttempt { throw CocoaError(.fileWriteOutOfSpace) }
            return try await food.save(draft, id: nil)
        }, rise: days.rise)

        model.setQuery("500")
        let quick = try #require(FoodDraft.quick(model.query, on: today))
        model.enqueue(quick)
        let first = try #require(await starts.next())
        model.enqueue(quick)
        first.resume()
        await waitForWrites(model)
        signals.finish()
        #expect(model.query == "500")
        #expect(model.notice == nil)
        let error = try #require(model.writeError)
        #expect(error.contains(today.iso) && error.contains("500 kcal"))
        await model.reload()
        await session.reload()
        #expect(attempts == 2 && session.revision == 1)
        #expect(session.snapshot?.entries.count == 1 && session.snapshot?.summary.known == 500)

        model.enqueue(quick)
        #expect(model.writeError == nil)
        await waitForWrites(model)
        await session.reload()
        #expect(attempts == 3 && session.snapshot?.entries.count == 2 && session.snapshot?.summary.known == 1000)
        #expect(model.query.isEmpty && model.notice?.text == "已添加 · 500 kcal" && model.writeError == nil)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func failedReuseThenForm(secondTapUsesNewQuery: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-02")
        let yesterday = try today.adding(days: -1)
        let session = LedgerSession(today: today, load: days.load)
        session.beginEntry()
        let (writes, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = writes.makeAsyncIterator()
        var attempts = 0
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            attempts += 1
            if attempts == 1 {
                await withCheckedContinuation { gate in _ = signals.yield(gate) }
                throw CocoaError(.fileWriteOutOfSpace)
            }
            return try await food.save(draft, id: nil)
        }, rise: days.rise)

        let milk = try FoodSpec(name: "牛奶", portion: "250ml", kcal: 150, category: .milk)
        model.setQuery("牛")
        model.enqueue(milk.draft(on: today))
        let first = try #require(await starts.next())
        let beef = try FoodSpec(name: "牛肉", portion: nil, kcal: 500, category: nil)
        if secondTapUsesNewQuery { model.setQuery("牛肉") }
        model.enqueue(beef.draft(on: today))
        if !secondTapUsesNewQuery { model.setQuery(" 苹果 ") }
        session.select(yesterday)
        first.resume()
        await waitForWrites(model)
        signals.finish()
        let error = try #require(model.writeError)
        #expect(error.contains(today.iso) && error.contains("牛奶") && error.contains("150 kcal"))
        #expect(model.query == (secondTapUsesNewQuery ? "" : " 苹果 "))
        #expect(session.selectedDay == yesterday && model.notice == nil)
        let saved = try await days.load(today, today: today)
        #expect(saved.entries.count == 1 && saved.summary.known == 500)

        model.setQuery(" 苹果 ")
        let form = model.formSubmission()
        let draft = FoodDraft.new(named: model.query, on: session.selectedDay)
        await form.submit(.save(draft, id: nil), onCommitted: session.didWrite)
        await session.reload()
        #expect(attempts == 3 && session.snapshot?.entries.count == 1 && session.selectedDay == yesterday)
        #expect(model.writeError == nil && form.writeError == nil)
        #expect(model.query.isEmpty && model.notice?.text == "已添加 ·  苹果 ")
    }

    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func retryByPhase(viaForm: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-02")
        let original = " 牛奶 500ml "
        let milk = try FoodSpec(name: "牛奶", portion: "500ml", kcal: 300, category: .milk)
        let draft = milk.draft(on: today)
        var attempts = 0
        var rises = 0
        var dayReads = 0
        var searches = 0
        let session = LedgerSession(today: today) { day, today in
            dayReads += 1
            if dayReads == 1 { throw CocoaError(.fileReadUnknown) }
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
        }, rise: { _, _ in
            rises += 1
            throw CocoaError(.fileReadUnknown)
        })
        let apple = try FoodSpec(name: "苹果", portion: nil, kcal: 60, category: .fruit)
        let template = try await model.templates.save(apple, id: nil)
        let form = model.formSubmission()
        func submit() async {
            if viaForm {
                await form.submit(.save(draft, id: nil), onCommitted: session.didWrite)
            } else {
                model.enqueue(draft)
                await waitForWrites(model)
            }
        }
        model.setQuery(original)
        let revision = model.revision
        await submit()
        if viaForm {
            #expect(model.query == original && model.notice == nil && form.writeError != nil)
        } else {
            #expect(model.query == original && model.notice == nil && model.writeError != nil)
        }
        #expect(model.revision == revision && session.revision == 0)
        await submit()
        #expect(rises == 1 && model.notice?.text == "已添加 · 牛奶")
        #expect(model.writeError == nil && form.writeError == nil)
        #expect(model.revision > revision && session.revision == 1)
        await model.reload()
        await session.reload()
        #expect(model.readError != nil && session.readError != nil)
        await model.reload()
        await session.reload()
        #expect(model.readError == nil && session.readError == nil)
        #expect(dayReads == 2 && searches == 2)
        #expect(model.results == ReuseResults(templates: [template], history: [milk]))
        let savedCount = session.snapshot?.entries.count
        #expect(savedCount == 1 && model.query.isEmpty)
        #expect(attempts == 2 && session.snapshot?.summary.known == 300)
    }

    @Test(.timeLimit(.minutes(1))) func singleNotice() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-02")
        let yesterday = try today.adding(days: -1)
        try await queue.write { db in
            try db.execute(sql: "INSERT INTO calorie_rules VALUES ('2026-05-02',2200,600,1,1)")
        }
        let initial = try #require(FoodDraft.quick("2200", on: today))
        _ = try await food.save(initial, id: nil)
        let session = LedgerSession(today: today, load: days.load)
        let model = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search,
                                   save: { try await food.save($0, id: nil) }, rise: days.rise)
        let milk = try FoodSpec(name: "牛奶", portion: nil, kcal: 150, category: .milk).draft(on: today)
        let quick = try #require(FoodDraft.quick("500", on: yesterday))
        var texts = [String]()
        for draft in [milk, milk, quick] {
            let previous = model.notice?.id
            model.enqueue(draft)
            await waitForWrites(model)
            if let previous { model.dismissNotice(id: previous) }
            texts.append(try #require(model.notice?.text))
        }
        #expect(texts == ["已添加 · 牛奶 · 轻微偏航", "已添加 · 牛奶", "已添加 · 500 kcal"])
        model.enqueue(try #require(FoodDraft.quick("300", on: today)))
        await waitForWrites(model)
        #expect(model.notice?.text == "已添加 · 300 kcal · 特殊场景")
        let id = try #require(model.notice?.id)
        model.dismissNotice(id: id)
        #expect(model.notice == nil)
    }
}
