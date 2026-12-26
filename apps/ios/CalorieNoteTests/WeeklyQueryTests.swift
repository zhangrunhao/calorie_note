import Foundation
import GRDB
import Testing

struct WeeklyQueryTests {
    private func repository(_ file: TestDatabase) throws -> DayRepository {
        let queue = try file.open()
        return DayRepository(queue: queue, food: FoodRepository(queue: queue))
    }

    private func add(_ kcal: Int64?, on day: Day, to days: DayRepository) async throws {
        var draft = FoodDraft.new(named: "样本", on: day)
        draft.kcalText = kcal.map { String($0) } ?? ""
        _ = try await days.food.save(draft, id: nil)
    }

    @Test func weekAndMonthSharePositivePastDays() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let monday = try Day("2026-12-07")
        let sunday = try Day("2026-12-13")
        let samples: [[Int64?]] = [[], [nil], [0], [800, nil], [1200], [1800], [600]]
        for (offset, meals) in samples.enumerated() {
            let day = try monday.adding(days: offset)
            for kcal in meals { try await add(kcal, on: day, to: days) }
        }
        try await days.apply(.mode(.exclude), on: sunday.adding(days: -1))
        let range = try CalendarGrid.range(for: monday)
        for today in [sunday, try sunday.adding(days: 1)] {
            let items = try await days.summaries(in: range, today: today)
            let month = CalendarGrid(days: items, month: monday, highlightedWeek: nil).average
            let week = try await days.weekSummary(starting: monday, today: today)
            let count = today == sunday ? 2 : 3
            let mean: Decimal = today == sunday ? 1000 : Decimal(2600) / 3
            #expect(month.count == count && month.value == mean)
            #expect(week.calorieDays == count && week.calories == mean)
        }
    }

    @Test func weekdayExclusionAndRollover() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let monday = try Day("2026-12-14")
        let tuesday = try monday.adding(days: 1)
        let wednesday = try monday.adding(days: 2)
        let thursday = try monday.adding(days: 3)
        let friday = try monday.adding(days: 4)
        try await add(500, on: monday, to: days)
        try await add(1500, on: monday, to: days)
        try await add(nil, on: monday, to: days)
        try await add(2400, on: tuesday, to: days)
        try await add(1800, on: wednesday, to: days)
        try await add(2500, on: friday, to: days)
        let weights = WeightRepository(queue: days.queue)
        _ = try await weights.save(day: tuesday, grams: 62000, expected: nil)
        _ = try await weights.save(day: friday, grams: 60000, expected: nil)
        let initial = try await days.weekly(scope: .recent, anchor: nil, today: wednesday)
        #expect(initial.rows.last?.calories == 2200 && initial.rows.last?.calorieDays == 2)
        #expect(initial.rows.last?.weight == 61 && initial.rows.last?.weightDays == 2)
        let calendar = try await days.summaries(in: monday...friday, today: wednesday)
        let home = try await days.load(monday, today: wednesday)
        #expect(calendar.first?.summary == home.summary && home.summary.unknown == 1)
        #expect(calendar.last?.summary.known == 2500 && calendar.last?.summary.included == false)
        #expect(CalorieEngine.average(calendar.map(\.summary)).value == initial.rows.last?.calories)
        try await days.apply(.mode(.exclude), on: tuesday)
        let excluded = try await days.weekly(scope: .year, anchor: nil, today: wednesday)
        #expect(excluded.rows.first?.calories == 2000 && excluded.rows.first?.calorieDays == 1)
        #expect(excluded.rows.first?.weight == 61)
        let tomorrow = try await days.weekly(scope: .year, anchor: nil, today: thursday)
        #expect(tomorrow.rows.first?.calories == 1900 && tomorrow.rows.first?.calorieDays == 2)
        try await days.apply(.mode(.exclude), on: wednesday)
        let pinned = try await days.weekly(scope: .year, anchor: nil, today: thursday)
        #expect(pinned.rows.first?.calories == 2000 && pinned.rows.first?.weight == 61)
    }

    @MainActor @Test func openWeekUsesNewDayEvenIfChartReloadFails() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let monday = try Day("2026-12-14")
        let tuesday = try monday.adding(days: 1)
        let wednesday = try monday.adding(days: 2)
        try await add(2000, on: monday, to: days)
        try await add(2400, on: tuesday, to: days)
        let session = LedgerSession(today: tuesday, load: days.load)
        let model = StatisticsModel(session: session) { query in
            if query.today == wednesday { throw CocoaError(.fileReadUnknown) }
            return try await days.weekly(scope: query.scope, anchor: query.anchor, page: query.page, today: query.today)
        }
        await model.reload()
        #expect(model.visible.last?.calories == 2000)
        session.refreshToday(try Date("2026-12-16T00:00:00Z", strategy: .iso8601), zone: .gmt)
        await model.reload()
        #expect(model.visible.isEmpty && model.readFailed)
        let after = try await days.weekSummary(starting: monday, today: session.today)
        #expect(after.calories == 2200 && after.calorieDays == 2)
        let outside = try await days.weekSummary(starting: monday, today: monday.adding(days: 70))
        #expect(outside.range == after.range && outside.calories == after.calories)
    }

    @Test func blankUnknownZeroAndBackfill() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let today = try Day("2026-12-18")
        let monday = try Day("2026-12-07")
        try await add(nil, on: monday, to: days)
        try await add(0, on: monday.adding(days: 1), to: days)
        let blank = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(!blank.hasSamples && blank.rows.first?.calorieDays == 0 && blank.rows.first?.calories == nil)
        try await add(300, on: monday, to: days)
        let filled = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(filled.rows.first?.calorieDays == 1 && filled.rows.first?.calories == 300)
        #expect(filled.rows.first?.weight == nil)
    }

    @Test func firstRecordMovesWithLedger() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let today = try Day("2026-12-18")
        let empty = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(empty.rows.count == 1 && !empty.hasSamples)
        try await add(500, on: today.adding(days: 10), to: days)
        try await days.changeGoal(.save(2100), today: Day("2025-01-01"))
        let future = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(future.rows.count == 1 && !future.hasSamples)
        try await days.apply(.note("样本"), on: Day("2026-12-02"))
        var draft = FoodDraft.new(named: "补记", on: try Day("2026-11-15"))
        draft.kcalText = "800"
        let entry = try await days.food.save(draft, id: nil)
        let first = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(first.range.lowerBound.iso == "2026-11-09")
        draft.day = try Day("2026-11-17")
        _ = try await days.food.save(draft, id: entry.id)
        let moved = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(moved.range.lowerBound.iso == "2026-11-16" && moved.rows.first?.calories == 800)
        try await days.food.delete(entry.id)
        let deleted = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(deleted.range.lowerBound.iso == "2026-11-30" && !deleted.hasSamples)
    }

    @Test func restoreAndRollbackRecomputeFirstWeek() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let today = try Day("2026-12-18")
        try await add(500, on: Day("2026-12-08"), to: days)
        let snapshot = try await days.queue.read { try BackupCodec.capture($0, createdAt: 1) }
        let external = file.url.deletingLastPathComponent().appending(path: "weekly.json")
        try snapshot.encoded().write(to: external)
        try await add(800, on: Day("2026-11-02"), to: days)
        let service = RestoreService(queue: days.queue)
        try await service.replace(with: service.prepare(.file(external)))
        let restored = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(restored.range.lowerBound.iso == "2026-12-07" && restored.rows.first?.calories == 500)
        try await service.replace(with: service.prepare(.safety))
        let rollback = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(rollback.range.lowerBound.iso == "2026-11-02" && rollback.rows.first?.calories == 800)
    }

    @Test func historyBatchesKeepAdjacentPointsAndEmptyWeeks() async throws {
        let file = TestDatabase()
        let days = try repository(file)
        let first = try Day("2010-11-01")
        let weights = WeightRepository(queue: days.queue)
        let today = try Day("2026-12-18")
        let latest = try Day("2025-12-22")
        for day in [first, try latest.adding(days: 25 * 7), try latest.adding(days: 26 * 7)] {
            _ = try await weights.save(day: day, grams: 61000, expected: nil)
        }
        let history = try await days.weekly(scope: .year, anchor: nil, today: today)
        try #require(history.rows.count == 52)
        #expect(history.rows[0].id == latest && history.rows[1].weightSegment == nil)
        #expect(history.rows[25].weightSegment == history.rows[25].id)
        #expect(history.rows[25].weightSegment == history.rows[26].weightSegment)
        #expect(history.rows[26].weight == 61 && history.rows.last?.hasSample == false)
        let oldest = try await days.weekly(scope: .year, anchor: nil, page: 16, today: today)
        #expect(oldest.rows.first?.id == first && oldest.rows.first?.weight == 61)
        #expect(try latest.adding(days: -15 * 52 * 7 - 1) == oldest.range.upperBound)
    }

    @Test func migratedWeightsMatchHome() async throws {
        let queue = try legacyWeights()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2026-12-18")
        let start = try Day("2026-12-07")
        let expected: [Int64?] = [61000, nil, 62000, 63000]
        for (index, grams) in expected.enumerated() {
            let home = try await days.load(start.adding(days: index), today: today)
            #expect(home.primaryWeight?.grams == grams)
        }
        let history = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(history.rows.first?.weight == 62 && history.rows.first?.weightDays == 3)
    }

    private func legacyWeights() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Migrations.make().migrate(queue, upTo: "v4")
        try queue.write { database in
            try database.execute(sql: """
                INSERT INTO weight_entries VALUES
                  ('C0000000-0000-4000-8000-000000000001','2026-12-07',61000,'morning',1,1,NULL),
                  ('C0000000-0000-4000-8000-000000000002','2026-12-07',65000,'night',1,1,NULL),
                  ('C0000000-0000-4000-8000-000000000003','2026-12-08',65000,'night',1,1,NULL),
                  ('C0000000-0000-4000-8000-000000000004','2026-12-09',62000,'morning',1,1,NULL),
                  ('C0000000-0000-4000-8000-000000000005','2026-12-10',63000,NULL,1,1,NULL)
                """)
        }
        try Migrations.make().migrate(queue)
        return queue
    }
}
