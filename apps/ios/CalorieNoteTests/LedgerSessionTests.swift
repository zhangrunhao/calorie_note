import Foundation
import Testing

@MainActor
struct LedgerSessionTests {
    @Test func rolloverSelection() throws {
        let evening = try Date("2026-12-31T23:00:00Z", strategy: .iso8601)
        let midnight = try Date("2027-01-01T00:00:00Z", strategy: .iso8601)
        let morning = try Date("2027-01-01T08:00:00Z", strategy: .iso8601)
        let start = Day.local(evening, zone: .gmt)
        let next = try Day("2027-01-01")
        let session = LedgerSession(today: start) { _, _ in throw CancellationError() }
        session.refreshToday(midnight, zone: .gmt)
        #expect(session.homeDay == next && session.today == next)

        let pinned = LedgerSession(today: start) { _, _ in throw CancellationError() }
        pinned.select(next)
        pinned.refreshToday(morning, zone: .gmt)
        pinned.refreshToday(try Date("2027-01-02T08:00:00Z", strategy: .iso8601), zone: .gmt)
        #expect(pinned.today != next && pinned.homeDay == next)

        let entry = LedgerSession(today: start) { _, _ in throw CancellationError() }
        entry.beginEntry()
        var draft = FoodDraft(day: entry.selectedDay)
        draft.name = "跨年草稿"
        entry.refreshToday(morning, zone: .gmt)
        #expect(entry.today == next && entry.selectedDay == start)
        #expect(draft.day == entry.selectedDay && draft.name == "跨年草稿")
        entry.didWrite(on: draft.day)
        entry.select(next)
        entry.beginEntry()
        #expect(entry.selectedDay == start)
        entry.didWrite(on: nil)
        entry.finishEntry()
        entry.finishEntry()
        #expect(entry.homeDay == start && entry.entryDay == nil)
        entry.select(next)
        entry.refreshToday(try Date("2027-01-02T08:00:00Z", strategy: .iso8601), zone: .gmt)
        #expect(entry.homeDay.iso == "2027-01-02")
    }

    @Test(.timeLimit(.minutes(1))) func latestReadWins() async throws {
        typealias Request = CheckedContinuation<DaySnapshot, Error>
        let (stream, requests) = AsyncStream<Request>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let day = try Day("2026-12-18")
        let session = LedgerSession(today: day) { _, _ in
            try await withCheckedThrowingContinuation { requests.yield($0) }
        }
        func snapshot(_ kcal: Int64) -> DaySnapshot {
            let facts = DayFacts(day: day, kcals: [kcal], target: nil, delta: nil, mode: .auto)
            return DaySnapshot(entries: [], summary: CalorieEngine.evaluate(facts, today: day))
        }
        let first = Task { await session.reload() }
        let oldest = try #require(await iterator.next())
        session.select(try day.adding(days: 1))
        let second = Task { await session.reload() }
        let stale = try #require(await iterator.next())
        session.select(day)
        let last = Task { await session.reload() }
        let newest = try #require(await iterator.next())
        newest.resume(returning: snapshot(600))
        await last.value
        stale.resume(throwing: CocoaError(.fileReadUnknown))
        await second.value
        oldest.resume(returning: snapshot(100))
        await first.value
        requests.finish()
        #expect(session.snapshot?.summary.known == 600 && session.readError == nil)
        session.select(try day.adding(days: -1))
        #expect(session.snapshot == nil)
    }
}
