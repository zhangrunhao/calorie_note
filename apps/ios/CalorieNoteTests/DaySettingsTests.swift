import Foundation
import GRDB
import Testing

struct DaySettingsTests {
    @Test func patchByField() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let yesterday = try Day("2026-12-17")
        let today = try yesterday.adding(days: 1)
        try await days.apply([.note("当天备注"), .sleep(4), .workout("散步"), .mode(.exclude)], on: yesterday, today: today)
        let snapshot = try await days.load(yesterday, today: today)
        #expect(snapshot.detail.hasNote && snapshot.summary.known == nil)
        var draft = DaySettingsDraft(snapshot)
        draft.target = "1800"
        try await days.apply([.workout("跑步")], on: yesterday, today: today)
        draft.delta = "invalid"
        try await days.apply(draft.changes(for: .details), on: yesterday, today: today)
        let updated = try await days.load(yesterday, today: today)
        #expect(updated.summary.target == 1800 && updated.version == nil && updated.defaults == nil)
        #expect(updated.detail.workout == "跑步")
        try await days.apply([.target(nil)], on: yesterday, today: today)
        let saved = try await days.load(yesterday, today: today)
        #expect(saved.detail.note == "当天备注" && saved.detail.sleep == 4 && saved.detail.mode == .exclude)
        #expect(saved.summary.target == nil && saved.detail.workout == "跑步")
        try await days.apply([.note(" \n"), .sleep(nil)], on: yesterday, today: today)
        let cleared = try await days.load(yesterday, today: today)
        #expect(!cleared.detail.hasNote && cleared.detail.sleep == nil && cleared.detail.mode == .exclude)
    }

    @Test func defaultEffectiveDay() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let selected = try Day("2026-12-17")
        let opened = try Day("2026-12-18")
        let saved = try Day("2026-12-19")
        try await days.apply([.target(1800), .note("保留")], on: selected, today: opened)
        var draft = DaySettingsDraft(try await days.load(selected, today: opened))
        draft.defaultTarget = "2000"
        draft.delta = "400"
        draft.target = ""
        draft.note = "不应写入"
        try await days.apply(draft.changes(for: .defaults), on: selected, today: saved)
        let history = try await days.load(selected, today: saved)
        let d18 = try await days.load(opened, today: opened)
        let d19 = try await days.load(saved, today: saved)
        #expect(history.detail.target == 1800 && history.detail.note == "保留")
        #expect(d18.defaults == nil && d19.defaults?.target == 2000)
    }

    @Test func changeDefaultsWhileViewingPast() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let yesterday = try Day("2026-12-17")
        let today = try yesterday.adding(days: 1)
        let tomorrow = try today.adding(days: 1)
        try await days.apply([.rule(CalorieRule(target: 2000, delta: 600))], on: yesterday, today: yesterday)
        try await days.apply([.target(2500)], on: today, today: today)
        var foodDraft = FoodDraft.new(named: "测试餐", on: today)
        foodDraft.kcalText = "2900"
        _ = try await food.save(foodDraft, id: nil)
        var draft = DaySettingsDraft(try await days.load(yesterday, today: today))
        draft.delta = "400"
        #expect(draft.preview(today: today)?.redStart == 2600)
        #expect(try await days.load(today, today: today).summary.level == .yellow)
        try await days.apply(draft.changes(for: .defaults), on: yesterday, today: today)
        let selected = try await days.load(yesterday, today: today)
        #expect(selected.version?.value.delta == 600 && selected.defaults?.delta == 400)
        #expect(try await days.load(today, today: today).summary.level == .red)
        var disable = DaySettingsDraft(selected)
        disable.defaultTarget = ""
        try await days.apply(disable.changes(for: .defaults), on: yesterday, today: today)
        let count = try await queue.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM calorie_rules") }
        #expect(count == 2)
        #expect(try await days.load(today, today: today).summary.level == .red)
        #expect(try await days.load(tomorrow, today: today).summary.target == nil)
        #expect(try await days.load(yesterday, today: today).summary.target == 2000)
    }

    @Test func singleGoalAndPreview() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let day = try Day("2026-12-18")
        var draft = DaySettingsDraft(try await days.load(day, today: day))
        #expect(try draft.changes(for: .details).isEmpty)
        #expect(try draft.changes(for: .defaults).isEmpty)
        draft.target = "2000"
        #expect(draft.preview(today: day) == nil)
        try await days.apply(draft.changes(for: .details), on: day, today: day)
        #expect(try await days.load(day, today: day).defaults == nil)
        draft.delta = "600"
        let preview = try #require(draft.preview(today: day))
        #expect([2000, 2001, 2599, 2600].map { preview.level(for: Decimal($0)) } == [.green, .yellow, .yellow, .red])
        #expect(draft.preview(today: try day.adding(days: 1)) == nil)
        try await days.apply(draft.changes(for: .defaults), on: day, today: day)
        let saved = try await days.load(day, today: day)
        #expect(saved.defaults == CalorieRule(target: nil, delta: 600))
        #expect(saved.summary.target == 2000 && saved.summary.level == nil)
        draft.delta = "0"
        #expect(throws: DaySettingsDraft.Invalid.self) { try draft.changes(for: .defaults) }
        draft.delta = ""
        draft.defaultTarget = "1800"
        #expect(throws: DaySettingsDraft.Invalid.self) { try draft.changes(for: .defaults) }
        draft.defaultTarget = ""
        draft.target = "0"
        #expect(throws: DaySettingsDraft.Invalid.self) { try draft.changes(for: .details) }
    }

    @Test func previewWhenLocalDateMovesBack() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let selected = try Day("2026-12-18")
        let today = try selected.adding(days: -1)
        try await days.apply([.rule(CalorieRule(target: 2000, delta: 600))], on: selected, today: selected)
        // After crossing a time zone, the selected date already has its own later rule version.
        var draft = DaySettingsDraft(try await days.load(selected, today: today))
        draft.defaultTarget = "1800"
        draft.delta = "400"
        #expect(draft.preview(today: today)?.redStart == 2600)
        try await days.apply(draft.changes(for: .defaults), on: selected, today: today)
        #expect(try await days.load(selected, today: today).summary.target == 2000)
        #expect(try await days.load(today, today: today).summary.target == 1800)
    }

    @Test func ruleFailureRollsBackDetails() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let day = try Day("2026-12-18")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await queue.write { database in
            try database.execute(sql: """
                CREATE TRIGGER reject_rule BEFORE INSERT ON calorie_rules
                BEGIN SELECT RAISE(ABORT, 'test'); END;
                """)
        }
        await #expect(throws: DatabaseError.self) {
            try await days.apply([.note("未保存"), .rule(CalorieRule(target: 1800, delta: 400))], on: day, today: day)
        }
        let reopened = try file.open()
        let reader = DayRepository(queue: reopened, food: FoodRepository(queue: reopened))
        let saved = try await reader.load(day, today: day)
        #expect(saved.detail.note == nil && saved.defaults == nil)
    }
}
