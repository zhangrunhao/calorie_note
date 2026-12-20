import Foundation
import GRDB
import Testing

struct DayRepositoryTests {
    @Test func perInsertRise() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let repository = DayRepository(queue: queue, food: food)
        let today = try Day("2026-01-05")
        try await queue.write { database in
            try database.execute(sql: "INSERT INTO calorie_rules VALUES ('2026-01-05',2200,600,1,1)")
        }
        var draft = FoodDraft.new(named: "餐点", on: today)
        draft.kcalText = "2200"
        let first = try await food.save(draft, id: nil)
        var levels = [Level?]()
        for kcal in ["1", "1", "598"] {
            draft.kcalText = kcal
            let entry = try await food.save(draft, id: nil)
            levels.append(try await repository.rise(after: entry, today: today))
        }
        #expect(levels == [.yellow, nil, .red])
        let snapshot = try await repository.load(today, today: today)
        #expect(snapshot.entries.count == 4 && snapshot.summary.known == 2800)
        try await food.delete(first.id)
        #expect(try await repository.rise(after: first, today: today) == nil)
    }

    @Test func ruleHistory() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let repository = DayRepository(queue: queue, food: food)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO calorie_rules VALUES ('2026-01-05',2200,600,1,1),
                    ('2026-01-07',NULL,600,2,2), ('2026-01-10',2000,400,3,3);
                INSERT INTO daily_details(record_date,target_override_kcal,created_at,updated_at)
                    VALUES ('2026-01-04',1800,1,1), ('2026-01-08',2500,1,1);
                """)
        }
        let monday = try Day("2026-01-05")
        var draft = FoodDraft.new(named: "晚餐", on: try monday.adding(days: -1))
        draft.kcalText = "1900"
        _ = try await food.save(draft, id: nil)
        let prior = try await repository.load(draft.day, today: monday).summary
        #expect(prior.balance == -100 && prior.level == nil)
        draft.day = try monday.adding(days: 3)
        draft.kcalText = "3100"
        _ = try await food.save(draft, id: nil)
        var days = [DaySummary]()
        for offset in 0...5 {
            let date = try monday.adding(days: offset)
            days.append(try await repository.load(date, today: monday).summary)
        }
        #expect(days.map(\.target) == [2200, 2200, nil, 2500, nil, 2000])
        #expect(days[3].level == .red && days[0].mode == .auto)
    }

    @Test func moveRepricesBothDays() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let repository = DayRepository(queue: queue, food: food)
        let today = try Day("2026-01-06")
        let yesterday = try today.adding(days: -1)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO calorie_rules VALUES ('2026-01-05',2200,600,1,1);
                INSERT INTO daily_details(record_date,note,target_override_kcal,
                    calorie_stats_mode,created_at,updated_at)
                    VALUES ('2026-01-05','原日',2200,'exclude',1,1), ('2026-01-06','次日',1800,'include',1,1);
                """)
        }
        var draft = FoodDraft.new(named: "聚餐", on: yesterday)
        draft.kcalText = "2200"
        _ = try await food.save(draft, id: nil)
        draft.day = today
        draft.kcalText = "600"
        let entry = try await food.save(draft, id: nil)
        draft.day = yesterday
        _ = try await food.save(draft, id: entry.id)
        let old = try await repository.load(today, today: today).summary
        let new = try await repository.load(yesterday, today: today).summary
        #expect(old.known == nil && new.known == 2800 && new.level == .red)
        #expect(old.target == 1800 && old.mode == .include && new.target == 2200 && new.mode == .exclude)
        let notes = try await queue.read { database in
            try String.fetchAll(database, sql: "SELECT note FROM daily_details ORDER BY record_date")
        }
        #expect(notes == ["原日", "次日"])
    }

    @Test func totalsFollowIndividualWrites() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let repository = DayRepository(queue: queue, food: food)
        let today = try Day("2026-03-10")
        let tomorrow = try today.adding(days: 1)
        func total() async throws -> Decimal? { try await repository.load(tomorrow, today: today).summary.known }
        var draft = FoodDraft.new(named: "牛奶", on: tomorrow)
        draft.kcalText = "150"
        _ = try await food.save(draft, id: nil)
        let second = try await food.save(draft, id: nil)
        var totals = [try await total()]
        draft.name = "牛奶一杯"
        _ = try await food.save(draft, id: second.id)
        totals.append(try await total())
        draft.kcalText = "300"
        _ = try await food.save(draft, id: second.id)
        totals.append(try await total())
        try await food.delete(second.id)
        totals.append(try await total())
        #expect(totals == [300, 300, 450, 150])
        let untouched = try await repository.load(today, today: today)
        #expect(untouched.summary.known == nil && untouched.entries.isEmpty)
    }
}
