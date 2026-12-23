import Foundation
import Testing

@MainActor
struct StatisticsModelTests {
    private func session() throws -> LedgerSession {
        LedgerSession(today: try Day("2026-12-18")) { _, _ in throw CancellationError() }
    }

    private func response(_ query: StatisticsModel.Query) throws -> WeeklyResult {
        let periods = try Periods(today: query.today, earliest: Day("2025-12-31"))
        let range = try periods.range(scope: query.scope, anchor: query.anchor)
        let rows = try WeeklySeries.rows(in: range, days: [], weights: [])
        return WeeklyResult(periods: periods, range: range, rows: rows)
    }

    @Test func pinnedWindowAndRollover() async throws {
        let session = try session()
        let model = StatisticsModel(session: session, read: { try response($0) })
        await model.reload()
        #expect(model.scope == .recent && model.visible.count == 8)
        #expect(model.visible.last?.id.iso == "2026-12-14" && !model.canMove(1))
        model.move(-1)
        await model.reload()
        let pinned = model.result?.range
        #expect(pinned?.upperBound.iso == "2026-12-13")
        let next = try Date("2027-01-08T06:00:00Z", strategy: .iso8601)
        session.refreshToday(next, zone: .gmt)
        #expect(model.result == nil)
        await model.reload()
        #expect(model.result?.range == pinned)
        model.show(.recent)
        await model.reload()
        #expect(model.result?.range.upperBound.iso == "2027-01-10" && !model.canMove(1))
        model.show(.recent)
        #expect(model.visible.count == 8)
    }

    @Test func allBrowsesWholeWeeksWithFixedAxes() async throws {
        let session = try session()
        let model = StatisticsModel(session: session, read: { try response($0) })
        model.show(.all)
        await model.reload()
        let full = try #require(model.result)
        #expect(full.range.lowerBound.iso == "2025-12-29" && full.rows.count > model.visible.count)
        #expect(model.visible.last?.id.iso == "2026-12-14" && !model.canMove(1))
        model.move(-2)
        #expect(model.visible.last?.id.iso == "2026-11-30" && model.result?.range == full.range)
        model.seek(0)
        #expect(model.visible.first?.id == full.range.lowerBound && !model.canMove(-1))
        session.didWrite(on: nil)
        await model.reload()
        #expect(model.visible.first?.id == full.range.lowerBound)
        model.show(.recent)
        await model.reload()
        #expect(model.visible.count == 8 && model.visible.last?.id.iso == "2026-12-14")
    }

    @Test(.timeLimit(.minutes(1))) func latestRangeWins() async throws {
        typealias Reply = CheckedContinuation<WeeklyResult, Error>
        let (requests, sender) = AsyncStream<Reply>.makeStream()
        var replies = requests.makeAsyncIterator()
        let session = try session()
        let model = StatisticsModel(session: session) { _ in
            try await withCheckedThrowingContinuation { sender.yield($0) }
        }
        let first = Task { await model.reload() }
        let oldest = try #require(await replies.next())
        model.show(.all)
        let history = try response(model.query)
        let second = Task { await model.reload() }
        let stale = try #require(await replies.next())
        model.show(.recent)
        let last = Task { await model.reload() }
        let current = try #require(await replies.next())
        current.resume(returning: try response(model.query))
        await last.value
        stale.resume(throwing: CocoaError(.fileReadUnknown))
        oldest.resume(returning: history)
        await first.value
        await second.value
        sender.finish()
        #expect(model.result?.rows.count == 8 && !model.readFailed)
    }

    @Test func revisionRejectsLateResultAndFailureCanRetry() async throws {
        let session = try session()
        var attempts = 0
        let model = StatisticsModel(session: session) { query in
            attempts += 1
            if attempts == 1 { session.didWrite(on: nil) }
            if attempts == 2 { throw CocoaError(.fileReadUnknown) }
            return try response(query)
        }
        await model.reload()
        #expect(model.result == nil && !model.readFailed)
        await model.reload()
        #expect(model.result == nil && model.readFailed)
        await model.reload()
        #expect(model.result?.hasSamples == false && !model.readFailed)
    }
}
