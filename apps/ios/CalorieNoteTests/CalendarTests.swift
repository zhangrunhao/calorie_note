import Foundation
import GRDB
import Testing

struct CalendarTests {
    @Test func leapMonth() throws {
        let leapDay = try Day("2024-02-29")
        let range = try leapDay.monthRange
        #expect(range.lowerBound.iso == "2024-02-01" && range.upperBound == leapDay)
        #expect(range.lowerBound.mondayIndex == 3)
        #expect(try leapDay.adjacentMonth(1).iso == "2024-03-01")
        #expect(try Day("2027-01-20").adjacentMonth(-1).iso == "2026-12-01")
        #expect(try Day("2026-12-07").mondayIndex == 0)
        #expect(try Day("2026-12-13").mondayIndex == 6)
        #expect(throws: Day.Invalid.self) { try Day("0001-01-01").adjacentMonth(-1) }
        #expect(throws: Day.Invalid.self) { try Day("9999-12-31").adjacentMonth(1) }
    }

    @Test func completeWeeksAcrossMonthsAndYears() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2027-01-04")
        for (start, monday, sunday) in [("2026-10-26", "2026-11-30", "2026-12-06"),
                                        ("2026-11-30", "2026-12-28", "2027-01-03")] {
            let first = try Day(monday)
            let last = try Day(sunday)
            let range = try CalendarGrid.range(for: first)
            #expect(range.lowerBound.iso == start && range.upperBound == last)
            let next = try CalendarGrid.range(for: last)
            #expect(next.lowerBound == first)
            for month in [first, last] {
                let items = try await days.summaries(in: CalendarGrid.range(for: month), today: today)
                let grid = CalendarGrid(days: items, month: month, highlightedWeek: first)
                let highlighted = grid.rows.filter(\.highlighted)
                try #require(highlighted.count == 1)
                let expected = try (0..<7).map { try first.adding(days: $0) }
                #expect(highlighted[0].days.map(\.id) == expected)
                #expect(grid.rows.allSatisfy { $0.days.count == 7 && $0.id.mondayIndex == 0 })
            }
        }
    }

    @Test func gridShowsNeighborsButCountsOnlyCurrentMonth() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let month = try Day("2026-12-01")
        let today = try Day("2027-01-04")
        for (date, kcal) in [("2026-11-30", "500"), ("2026-12-01", "800"), ("2027-01-03", "900")] {
            var draft = FoodDraft.new(named: "样本", on: try Day(date))
            draft.kcalText = kcal
            _ = try await days.food.save(draft, id: nil)
        }
        let items = try await days.summaries(in: CalendarGrid.range(for: month), today: today)
        let grid = CalendarGrid(days: items, month: month, highlightedWeek: nil)
        #expect(grid.rows.first?.days.first?.summary.known == 500)
        #expect(grid.rows.last?.days.last?.summary.known == 900)
        #expect(grid.rows.allSatisfy { !$0.highlighted })
        #expect(grid.average.count == 1 && grid.average.value == 800)
    }

    @Test func correctionsAndMovesMatchDailyResults() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let first = try Day("2026-12-07")
        let second = try first.adding(days: 1)
        let today = try second.adding(days: 1)
        func summaries() async throws -> [DaySummary] {
            let items = try await days.summaries(in: first...second, today: today)
            try #require(items.map(\.id) == [first, second])
            for item in items {
                let single = try await days.load(item.id, today: today)
                #expect(item.summary == single.summary)
            }
            return items.map(\.summary)
        }
        let empty = try await summaries()
        #expect(empty.allSatisfy { $0.known == nil })
        let backup = try await BackupCodec.snapshot(queue).summary
        #expect(backup.entries == 0 && backup.details == 0 && backup.range == nil)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO calorie_rules VALUES ('2026-12-07',2200,600,1,1), ('2026-12-08',2000,400,2,2)
                """)
        }
        var draft = FoodDraft.new(named: "样本", on: first)
        let entry = try await days.food.save(draft, id: nil)
        #expect(try await summaries().map(\.known) == [0, nil])
        draft.kcalText = "2400"
        _ = try await days.food.save(draft, id: entry.id)
        let filled = try await summaries()
        #expect(filled[0].balance == -200 && filled[0].level == .yellow)
        draft.day = second
        _ = try await days.food.save(draft, id: entry.id)
        let moved = try await summaries()
        #expect(moved[0].known == nil && moved[0].level == nil && moved[0].balance == nil)
        #expect(moved[1].balance == -400 && moved[1].level == .red)
        try await days.food.delete(entry.id)
        let deleted = try await summaries()
        #expect(deleted.allSatisfy { $0.known == nil && $0.level == nil && $0.balance == nil })
    }

    @Test func wholeMonthMatchesDailyResults() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2024-02-07")
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO calorie_rules VALUES ('2024-01-01',1000,500,1,1),('2024-02-08',NULL,400,2,2),
                    ('2024-02-10',1200,600,3,3);
                INSERT INTO daily_details(record_date,note,target_override_kcal,created_at,updated_at) VALUES
                    ('2024-02-01','只有备注',NULL,1,1),('2024-02-09',NULL,1600,1,1);
                """)
        }
        for (date, kcal) in [("2024-01-31", "3000"), ("2024-02-02", ""), ("2024-02-03", "0"),
                             ("2024-02-05", "1000"), ("2024-02-05", ""), ("2024-02-07", "500"),
                             ("2024-02-09", "2000"), ("2024-03-01", "3000")] {
            var draft = FoodDraft(day: try Day(date))
            draft.name = "样本"
            draft.kcalText = kcal
            _ = try await days.food.save(draft, id: nil)
        }
        var removed = FoodDraft.new(named: "已移除", on: today)
        removed.kcalText = "2000"
        let entry = try await days.food.save(removed, id: nil)
        try await days.food.delete(entry.id)
        let range = try today.monthRange
        let month = try await days.summaries(in: range, today: today)
        try #require(month.count == 29)
        for item in month {
            let single = try await days.load(item.summary.day, today: today)
            #expect(item.summary == single.summary && item.hasNote == single.detail.hasNote)
        }
        #expect(month[0].hasNote && month[0].summary.known == nil && !month[1].hasNote)
        #expect(month[0].summary.level == nil && month[0].summary.balance == nil)
        #expect(month[1].summary.known == 0 && month[1].summary.level == .green && month[1].summary.balance == 1000)
        #expect(month[1].summary.unknown == 1 && month[2].summary.known == 0)
        #expect(month[4].summary.level == .green && month[4].summary.unknown == 1)
        #expect(month[4].summary.balance == 0 && month[6].summary.known == 500)
        #expect(month[7].summary.target == nil && month[8].summary.level == .red)
        #expect(month[9].summary.target == 1200 && month[28].summary.known == nil)
        try await checkDeltas(month, days: days, today: today)
        try await checkAverages(month, days: days, today: today)
    }

    private func checkAverages(_ month: [CalendarDay], days: DayRepository, today: Day) async throws {
        let range = try today.monthRange
        let automatic = CalorieEngine.average(month.map(\.summary))
        #expect(automatic.count == 1 && automatic.value == 1000)
        #expect(month[8].summary.known == 2000 && !month[8].summary.included)
        try await days.apply(.mode(.exclude), on: month[4].id)
        let changed = try await days.summaries(in: range, today: today)
        let manual = CalorieEngine.average(changed.map(\.summary))
        #expect(manual.count == 0 && manual.value == nil)
        #expect(changed[4].summary.known == 1000 && changed[4].summary.level == .green)
        try await days.apply(.mode(.auto), on: month[4].id)
        let nextDay = try today.adding(days: 1)
        let rollover = try await days.summaries(in: range, today: nextDay)
        #expect(rollover[6].summary.included && !month[6].summary.included)
        #expect(!rollover[2].summary.included && !rollover[1].summary.included)
        #expect(CalorieEngine.average(rollover.map(\.summary)).value == 750)
    }

    private func checkDeltas(_ month: [CalendarDay], days: DayRepository, today: Day) async throws {
        let deltas = [0, 7, 8, 9].map { month[$0].summary.delta }
        #expect(deltas == [500, 400, 400, 600])
        let before = try await days.load(Day("2023-12-31"), today: today)
        #expect(before.summary.delta == nil)
    }
}
