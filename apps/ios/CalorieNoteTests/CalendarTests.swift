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
        #expect(month[1].summary.unknown == 1 && month[2].summary.known == 0)
        #expect(month[4].summary.level == .green && month[4].summary.unknown == 1)
        #expect(month[7].summary.target == nil && month[8].summary.level == .red)
        #expect(month[9].summary.target == 1200 && month[28].summary.known == nil)
        try await checkDeltas(month, days: days, today: today)
        let automatic = CalorieEngine.average(month.map(\.summary))
        #expect(automatic.count == 2 && automatic.value == 1500)
        for index in [1, 2] {
            try await days.apply([.mode(.include)], on: month[index].summary.day, today: today)
        }
        let changed = try await days.summaries(in: range, today: today)
        let manual = CalorieEngine.average(changed.map(\.summary))
        #expect(manual.count == 3 && manual.value == 1000)
        let nextDay = try today.adding(days: 1)
        let rollover = try await days.summaries(in: range, today: nextDay)
        #expect(rollover[6].summary.included && !month[6].summary.included)
        #expect(rollover[2].summary.included && !rollover[1].summary.included)
    }

    private func checkDeltas(_ month: [CalendarDay], days: DayRepository, today: Day) async throws {
        let deltas = [0, 7, 8, 9].map { month[$0].summary.delta }
        #expect(deltas == [500, 400, 400, 600])
        let before = try await days.load(Day("2023-12-31"), today: today)
        #expect(before.summary.delta == nil)
    }
}
