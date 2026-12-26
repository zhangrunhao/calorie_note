import Foundation
import GRDB
import Testing

struct DaySettingsTests {
    private let file = TestDatabase()

    @Test func clearingEmptyFieldsDoesNotExtendHistory() async throws {
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let past = try Day("2025-12-18")
        try await days.apply(.note(" \n　"), on: past)
        try await days.apply(.sleep(nil), on: past)
        let export = try await BackupCodec.snapshot(queue)
        #expect(export.summary.details == 0 && export.summary.range == nil)
        let weeks = try await days.weekly(scope: .year, anchor: nil, today: Day("2026-12-18"))
        #expect(weeks.rows.count == 1 && !weeks.hasSamples)
    }

    @Test func patchByField() async throws {
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let day = try Day("2026-12-17")
        let today = try day.adding(days: 1)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO daily_details VALUES ('2026-12-17',4,'散步','原备注',1800,'auto',1,1)
                """)
        }
        let note = "  原备注\n酒精咖啡茶：原文  "
        try await days.apply(.note(note), on: day)
        try await days.apply(.mode(.exclude), on: day)
        try await days.apply(.sleep(5), on: day)
        try await days.apply(.note(note), on: day)
        let saved = try await days.load(day, today: today)
        #expect(saved.detail.hasNote && saved.detail.note == note && saved.detail.sleep == 5)
        #expect(saved.detail.workout == "散步" && saved.detail.mode == .exclude)
        #expect(saved.summary.target == 1800 && saved.summary.delta == nil)
        try await days.apply(.note(" \n"), on: day)
        try await days.apply(.sleep(nil), on: day)
        let cleared = try await days.load(day, today: today)
        #expect(!cleared.detail.hasNote && cleared.detail.sleep == nil && cleared.detail.mode == .exclude)
        #expect(cleared.detail.workout == "散步" && cleared.summary.target == 1800)
        #expect(try await days.load(today, today: today).detail == DayDetail())
    }

    @Test func validGoalIsNotCancellation() async throws {
        for text in ["", " ", "0", "-1", "+1", "1.1", "0x10", "2,200", "9223372036854775808"] {
            #expect(GoalChange.validTarget(text) == nil)
        }
        #expect(GoalChange.validTarget(" 2200 ") == 2200)
        #expect(GoalChange.validTarget(String(Int64.max)) == .max)
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let day = try Day("2026-12-18")
        await #expect(throws: GoalChange.Invalid.self) { try await days.changeGoal(.save(0), today: day) }
        #expect(try await days.load(day, today: day).todayTarget == nil)
    }

    @Test func saveUsesOperationDayAndDoesNotGradeHistory() async throws {
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let opened = try Day("2026-12-18")
        let saved = try opened.adding(days: 1)
        let selected = try saved.adding(days: 1)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO daily_details VALUES ('2026-12-18',NULL,NULL,'过去',1800,'auto',1,1),
                    ('2026-12-19',4,'散步','今天',1700,'exclude',1,1),
                    ('2026-12-20',NULL,NULL,'未来',1500,'auto',1,1);
                """)
        }
        let sample = try FoodSpec(name: "样本", kcal: 1900, category: nil)
        for day in [opened, saved, selected] { _ = try await days.food.save(sample.draft(on: day), id: nil) }
        let before = try await days.load(selected, today: saved)
        #expect(before.todayTarget == 1700 && before.summary.target == 1500)
        try await days.changeGoal(.save(2200), today: saved)
        let history = try await days.load(opened, today: saved)
        #expect(history.todayTarget == 2200 && history.summary.target == 1800)
        #expect(history.summary.balance == -100 && history.summary.level == nil && history.detail.note == "过去")
        let current = try await days.load(saved, today: saved)
        #expect(current.detail == DayDetail(note: "今天", sleep: 4, workout: "散步", mode: .exclude))
        #expect(current.summary.target == 2200 && current.summary.delta == 600)
        let future = try await days.load(selected, today: saved)
        #expect(future.detail.target == nil && future.detail.note == "未来" && future.summary.target == 2200)
    }

    @Test func sameGoalAndCancellationReplaceFutureOverrides() async throws {
        let queue = try file.open()
        let today = try Day("2026-12-18")
        let future = try today.adding(days: 3)
        let yesterday = try today.adding(days: -1)
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO calorie_rules VALUES ('2026-12-17',2000,400,1,1),('2026-12-20',1500,350,2,2);
                INSERT INTO daily_details VALUES ('2026-12-18',NULL,NULL,NULL,1800,'auto',1,1),
                    ('2026-12-21',4,NULL,'未来',1900,'auto',1,1);
                """)
        }
        let sample = try FoodSpec(name: "样本", kcal: 2400, category: nil)
        _ = try await days.food.save(sample.draft(on: yesterday), id: nil)
        _ = try await days.food.save(sample.draft(on: today), id: nil)
        try await days.changeGoal(.save(2000), today: today)
        #expect(try await days.load(today, today: today).summary.level == .red)
        #expect(try await days.load(future, today: today).summary.target == 2000)
        try await days.changeGoal(.cancel, today: today)
        let disabled = try await days.load(today, today: today).summary
        #expect(disabled.known == 2400 && disabled.level == nil && disabled.balance == nil)
        #expect(disabled.target == nil && disabled.delta == 400)
        #expect(try await days.load(yesterday, today: today).summary.target == 2000)
        let later = try await days.load(future, today: today)
        #expect(later.summary.target == nil && later.summary.delta == 350 && later.detail.note == "未来")
        try queue.close()
        let reopened = try file.open()
        let next = DayRepository(queue: reopened, food: FoodRepository(queue: reopened))
        try await next.changeGoal(.save(2100), today: today)
        let resumed = try await next.load(today, today: today).summary
        #expect(resumed.delta == 400 && resumed.level == .yellow)
        let history = try await next.load(yesterday, today: today).summary
        #expect(history.target == 2000 && history.delta == 400 && history.level?.title == "热量超标")
        #expect(try await reopened.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM calorie_rules") } == 3)
    }

    @Test func cancelFutureRuleWithNoCurrentTarget() async throws {
        let queue = try file.open()
        try await queue.write(BackupFixture.seed)
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2026-12-08")
        let tomorrow = try today.adding(days: 1)
        let future = try await days.load(tomorrow, today: today)
        let opened = GoalEditor(snapshot: try await days.load(today, today: today), today: today)
        let afterMidnight = try await days.load(tomorrow, today: tomorrow)
        #expect(opened.target == nil && GoalEditor.activeTarget(in: afterMidnight, today: tomorrow) == 1900)
        #expect(future.todayTarget == nil && future.detail.target == nil)
        #expect(GoalEditor(snapshot: future, today: today).target == 1900)
        let past = try await days.load(today.adding(days: -1), today: today)
        #expect(GoalEditor(snapshot: past, today: today).target == nil)
        try await days.changeGoal(.cancel, today: today)
        #expect(try await days.load(tomorrow, today: today).summary.target == nil)
    }

    @Test func ruleFailureRollsBackOverrides() async throws {
        let queue = try file.open()
        let today = try Day("2026-12-18")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO daily_details VALUES ('2026-12-18',NULL,NULL,'保留',1500,'exclude',1,1);
                CREATE TRIGGER reject_rule BEFORE INSERT ON calorie_rules
                BEGIN SELECT RAISE(ABORT, 'test'); END;
                """)
        }
        await #expect(throws: DatabaseError.self) { try await days.changeGoal(.save(2000), today: today) }
        let original = try await days.load(today, today: today)
        #expect(original.detail == DayDetail(note: "保留", target: 1500, mode: .exclude))
        #expect(original.summary.delta == nil && original.todayTarget == 1500)
        try await days.changeGoal(.cancel, today: today)
        let cleared = try await days.load(today, today: today)
        #expect(cleared.summary.target == nil && cleared.summary.delta == nil && cleared.detail.note == "保留")
    }
}
