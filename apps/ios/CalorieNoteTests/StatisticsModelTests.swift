import Foundation
import Testing

@MainActor
struct StatisticsModelTests {
    private func session() throws -> LedgerSession {
        LedgerSession(today: try Day("2026-12-18")) { _, _ in throw CancellationError() }
    }

    private func summaries(_ range: ClosedRange<Day>, _ today: Day, amounts: [String: Int64]) throws -> [DaySummary] {
        try Periods.intersections(in: range, by: .day).map { slot in
            let day = slot.lowerBound
            let values = amounts[day.iso].map { [$0] } ?? []
            return CalorieEngine.evaluate(DayFacts(day: day, kcals: values, target: nil, delta: nil, mode: .auto),
                                          today: today)
        }
    }

    @Test func selectionAndRollover() async throws {
        let session = try session()
        let model = StatisticsModel(session: session, read: { range, today in
            try summaries(range, today, amounts: ["2026-12-09": 700, "2026-12-15": 800])
        }, write: { _, _, _ in })
        await model.reload()
        #expect(model.showsChart && model.period == .week && model.rows.count == 8)
        #expect(model.selected?.value == 700)
        model.showsChart = false
        model.move(1)
        await model.reload()
        #expect(model.selected == nil && model.rows.count == 8)
        let pinned = model.range
        let next = try Date("2027-01-08T06:00:00Z", strategy: .iso8601)
        session.refreshToday(next, zone: .gmt)
        await model.reload()
        #expect(model.range == pinned && !model.showsChart)
        model.recent()
        await model.reload()
        #expect(model.range.upperBound.iso == "2027-01-10" && model.selected?.value == 800)
    }

    @Test func writePreservesDetailsAndSelection() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let session = try session()
        let day = try Day("2026-12-09")
        try await repo.apply([.note("备注"), .sleep(5), .workout("散步"), .target(2000)], on: day, today: session.today)
        let weight = WeightRepository(queue: queue)
        _ = try await weight.save(day: day, grams: 60010, expected: nil)
        var food = FoodDraft.new(named: "样本", on: day)
        food.kcalText = "800"
        let entry = try await repo.food.save(food, id: nil)
        let before = try await repo.load(day, today: session.today)
        let model = StatisticsModel(session: session, repository: repo)
        await model.reload()
        let original = try #require(model.selected)
        model.select(original.id)
        await model.setMode(.exclude, on: day)
        await model.reload()
        #expect(session.revision == 1 && session.homeDay == session.today)
        #expect(model.selected?.id == original.id && model.selected?.value == nil)
        let after = try await repo.load(day, today: session.today)
        var changed = before.detail
        changed.mode = .exclude
        #expect(after.detail == changed && after.weights == before.weights && after.entries == before.entries)
        food.day = try Day("2026-12-16")
        _ = try await repo.food.save(food, id: entry.id)
        session.didWrite(on: nil)
        await model.reload()
        #expect(model.rows.last?.value == 800 && model.selected?.days[2].known == nil)
        try await repo.food.delete(entry.id)
        session.didWrite(on: nil)
        await model.reload()
        #expect(model.rows.last?.value == nil)
    }

    @Test(.timeLimit(.minutes(1))) func latestPageWins() async throws {
        typealias Reply = CheckedContinuation<[DaySummary], Error>
        let (requests, sender) = AsyncStream<Reply>.makeStream()
        var replies = requests.makeAsyncIterator()
        let session = try session()
        let model = StatisticsModel(session: session, read: { _, _ in
            try await withCheckedThrowingContinuation { sender.yield($0) }
        }, write: { _, _, _ in })
        let first = Task { await model.reload() }
        let oldest = try #require(await replies.next())
        model.move(1)
        let second = Task { await model.reload() }
        let stale = try #require(await replies.next())
        model.recent()
        let last = Task { await model.reload() }
        let current = try #require(await replies.next())
        current.resume(returning: try summaries(model.range, session.today, amounts: ["2026-12-08": 123]))
        await last.value
        stale.resume(throwing: CocoaError(.fileReadUnknown))
        oldest.resume(returning: [])
        await first.value
        await second.value
        sender.finish()
        #expect(model.selected?.value == 123 && !model.readFailed)
    }

    @Test(.timeLimit(.minutes(1))) func writeAndRefreshFailures() async throws {
        let (stream, sender) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let session = try session()
        var writes = 0
        let model = StatisticsModel(session: session, read: { _, _ in throw CocoaError(.fileReadUnknown) },
                                    write: { _, _, _ in
            writes += 1
            if writes == 1 { throw CocoaError(.fileWriteUnknown) }
            if writes == 2 { await withCheckedContinuation { sender.yield($0) } }
        })
        await model.setMode(.include, on: session.today)
        #expect(model.writeError != nil && session.revision == 0)
        let one = Task { await model.setMode(.include, on: session.today) }
        let waiting = try #require(await iterator.next())
        await model.setMode(.exclude, on: session.today)
        waiting.resume()
        await one.value
        sender.finish()
        await model.reload()
        await model.reload()
        #expect(writes == 2 && session.revision == 1 && model.readFailed && model.saving.isEmpty)
    }
}
