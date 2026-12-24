import Foundation
import Testing

@MainActor
struct StatisticsModelTests {
    private func session() throws -> LedgerSession {
        LedgerSession(today: try Day("2026-12-18")) { _, _ in throw CancellationError() }
    }

    private func response(_ query: StatisticsModel.Query, first: String = "2025-12-15") throws -> WeeklyResult {
        let periods = try Periods(today: query.today, earliest: Day(first))
        let range = try periods.range(scope: query.scope, anchor: query.anchor, page: query.page)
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

    @Test func recentDragClampsAndResumesFollowingCurrentWeek() async throws {
        let session = try session()
        let model = StatisticsModel(session: session) { try response($0, first: "2026-10-12") }
        await model.reload()
        model.move(-6)
        await model.reload()
        #expect(model.visible.first?.id.iso == "2026-10-12" && !model.canMove(-1))
        model.move(1)
        await model.reload()
        #expect(model.visible.first?.id.iso == "2026-10-19" && model.canMove(1))
        model.move(6)
        await model.reload()
        #expect(model.visible.first?.id.iso == "2026-10-26" && model.query.anchor == nil && !model.canMove(1))
        session.refreshToday(try Date("2026-12-21T00:00:00Z", strategy: .iso8601), zone: .gmt)
        await model.reload()
        #expect(model.visible.last?.id.iso == "2026-12-21")
    }

    @Test func yearPagesIncludeEmptyWeeksAndReverseFromShortPage() async throws {
        let session = try session()
        let model = StatisticsModel(session: session, read: { try response($0) })
        model.show(.year)
        await model.reload()
        let full = try #require(model.result)
        #expect(full.range.lowerBound.iso == "2025-12-22" && model.visible.count == 52)
        #expect(!full.hasSamples && model.canMove(-1) && !model.canMove(1))
        model.move(-1)
        #expect(model.result == nil && model.query.page == 1)
        await model.reload()
        #expect(model.visible.count == 1 && model.visible.first?.id.iso == "2025-12-15")
        #expect(!model.canMove(-1) && model.canMove(1))
        model.move(1)
        await model.reload()
        #expect(model.result?.range == full.range)
        model.move(-1)
        model.show(.recent)
        await model.reload()
        #expect(model.visible.count == 8 && model.visible.last?.id.iso == "2026-12-14")
        model.show(.year)
        await model.reload()
        #expect(model.result?.range == full.range)
    }

    @Test func yearSelectionUsesLoadedRowsWithoutChangingQuery() async throws {
        let session = try session()
        var reads = 0
        let model = StatisticsModel(session: session) { query in
            reads += 1
            return try response(query)
        }
        model.show(.year)
        await model.reload()
        let query = model.query
        let monday = try Day("2026-09-21")
        model.selectWeek(monday)
        #expect(model.selectedWeek?.id == monday && model.selectedWeek?.hasSample == false)
        model.selectWeek(try Day("2025-12-15"))
        #expect(model.selectedWeek?.id == monday && model.query == query && reads == 1)
        session.didWrite(on: nil)
        #expect(model.selectedWeek == nil)
        await model.reload()
        #expect(model.selectedWeek?.id == monday && reads == 2)
        model.move(-1)
        #expect(model.selectedWeek == nil)
        await model.reload()
        #expect(model.selectedWeek?.id.iso == "2025-12-15")
        model.move(1)
        await model.reload()
        #expect(model.selectedWeek?.id.iso == "2026-12-14")
    }

    @Test func shorterHistoryResetsInvalidPageAndPin() async throws {
        let session = try session()
        let model = StatisticsModel(session: session) { query in
            try response(query, first: query.revision == 1 ? "2026-11-30" : "2024-12-16")
        }
        model.show(.year)
        await model.reload()
        model.move(-1)
        await model.reload()
        model.move(-1)
        await model.reload()
        #expect(model.query.page == 2)
        session.didWrite(on: nil)
        await model.reload()
        #expect(model.visible.count == 3 && model.query.page == 0)
        #expect(!model.canMove(-1) && !model.canMove(1))
        session.didWrite(on: nil)
        await model.reload()
        #expect(model.visible.count == 52 && !model.canMove(1))
        model.show(.recent)
        await model.reload()
        model.move(-2)
        await model.reload()
        session.refreshToday(try Date("2026-12-01T00:00:00Z", strategy: .iso8601), zone: .gmt)
        await model.reload()
        #expect(model.query.anchor == nil && !model.canMove(1))
        session.refreshToday(try Date("2026-12-21T00:00:00Z", strategy: .iso8601), zone: .gmt)
        await model.reload()
        #expect(model.visible.last?.id.iso == "2026-12-21")
    }

    @Test func returningBeforeNextReadInvalidatesOriginalTaskKey() async throws {
        let session = try session()
        let model = StatisticsModel(session: session, read: { try response($0) })
        await model.reload()
        let key = model.query
        model.show(.year)
        model.show(.recent)
        #expect(model.query != key && model.result == nil)
        await model.reload()
        #expect(model.visible.count == 8)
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
        model.show(.year)
        let history = try response(model.query)
        let second = Task { await model.reload() }
        let stale = try #require(await replies.next())
        model.show(.recent)
        let third = Task { await model.reload() }
        let sameKey = try #require(await replies.next())
        let last = Task { await model.reload() }
        let current = try #require(await replies.next())
        current.resume(returning: try response(model.query))
        await last.value
        sameKey.resume(throwing: CocoaError(.fileReadUnknown))
        await third.value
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
