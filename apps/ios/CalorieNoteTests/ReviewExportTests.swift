import Foundation
import GRDB
import Testing

struct ReviewExportTests {
    private typealias Object = [String: Any]
    private let database = TestDatabase()

    private func makeRepository() throws -> DayRepository {
        let queue = try database.open()
        return DayRepository(queue: queue, food: FoodRepository(queue: queue))
    }

    private func decode(_ file: ReviewFile) throws -> Object {
        let object = try JSONSerialization.jsonObject(with: file.data) as? Object
        return try #require(object)
    }

    private func add(_ date: String, _ kcal: String, to repo: DayRepository, name: String = "样本") async throws {
        var draft = FoodDraft(day: try Day(date))
        draft.name = name
        draft.kcalText = kcal
        draft.category = .meal
        draft.note = "单笔备注"
        _ = try await repo.food.save(draft, id: nil)
    }

    @Test func dailyWeightIsExplicitNull() async throws {
        let repo = try makeRepository()
        try await repo.queue.write(BackupFixture.addDailyWeight)
        let day = try Day("2026-12-08")
        let file = try await ReviewExport(days: repo).make(range: day...day, today: day)
        let report = try decode(file)
        #expect(report["version"] as? Int == 2)
        let days = try #require(report["days"] as? [Object])
        let weights = try #require(days.first?["weights"] as? [Object])
        let weight = try #require(weights.first)
        #expect(weight["tag"] is NSNull && weight["weightKg"] as? Double == 65.35)
    }

    @Test func clippedRange() async throws {
        let repo = try makeRepository()
        let start = try Day("2026-01-31")
        let end = try Day("2026-02-01")
        let today = try Day("2026-12-18")
        try await repo.apply([.rule(CalorieRule(target: 2200, delta: 400))], on: start, today: Day("2026-01-01"))
        try await repo.apply([.sleep(4), .workout("散步"), .note("当天备注")], on: start, today: today)
        try await add("2026-01-30", "8888", to: repo, name: "范围之前")
        try await add(start.iso, "1000", to: repo)
        try await add(start.iso, "", to: repo, name: "热量未知")
        try await add(end.iso, "1001", to: repo)
        try await add("2026-02-02", "9999", to: repo, name: "范围之后")
        try await repo.queue.write { database in
            try database.execute(sql: """
                INSERT INTO weight_entries VALUES (?, ?, 65010, 'morning', 1, 1, NULL),
                                                  (?, ?, 65200, 'night', 2, 2, NULL)
                """, arguments: [UUID().uuidString, start.iso, UUID().uuidString, start.iso])
        }
        _ = try await WeightRepository(queue: repo.queue).save(day: today, grams: 70000, expected: nil)
        var deleted = FoodDraft(day: end)
        deleted.name = "正式删除"
        let removed = try await repo.food.save(deleted, id: nil)
        try await repo.food.delete(removed.id)
        let file = try await ReviewExport(days: repo).make(range: start...end, today: today)
        #expect(file.filename == "calorie-note-review_2026-01-31_2026-02-01.json")
        #expect(file.foodCount == 3 && file.weightCount == 2)
        let report = try decode(file)
        #expect(Set(report.keys) == ["type", "version", "from", "to", "days", "weeks", "months"])
        #expect(report["type"] as? String == "calorie-note.review" && report["version"] as? Int == 2)
        let days = try #require(report["days"] as? [Object])
        #expect(days.compactMap { $0["date"] as? String } == [start.iso, end.iso])
        let weeks = try #require(report["weeks"] as? [Object])
        let months = try #require(report["months"] as? [Object])
        #expect(weeks.count == 1 && weeks.first?["averageKcal"] as? Double == 1000.5)
        #expect(weeks.first?["from"] as? String == start.iso && weeks.first?["to"] as? String == end.iso)
        #expect(months.compactMap { $0["includedDays"] as? Int } == [1, 1])
        #expect(months.compactMap { $0["averageKcal"] as? Int } == [1000, 1001])
        try verifyRecord(#require(days.first))
        let json = try #require(String(data: file.data, encoding: .utf8))
        #expect(!json.contains("范围之") && !json.contains("正式删除") && !json.contains("createdAt"))
    }

    private func verifyRecord(_ row: Object) throws {
        #expect(row["targetKcal"] as? Int == 2200 && row["thresholdDeltaKcal"] as? Int == 400)
        #expect(row["totalKcal"] as? Int == 1000 && row["unknownCount"] as? Int == 1)
        #expect(row["grade"] as? String == "达标" && row["included"] as? Bool == true)
        #expect(row["sleepQuality"] as? String == "好" && row["workoutNote"] as? String == "散步")
        #expect(row["note"] as? String == "当天备注")
        let entries = try #require(row["entries"] as? [Object])
        #expect(entries.count == 2 && entries.contains { $0["name"] as? String == "样本" })
        #expect(entries.contains { $0["kcal"] is NSNull })
        let meal = try #require(entries.first)
        #expect(Set(meal.keys) == ["name", "portion", "kcal", "category", "note"])
        #expect(meal["portion"] is NSNull && meal["note"] as? String == "单笔备注")
        #expect(meal["category"] as? String == "正餐")
        let weights = try #require(row["weights"] as? [Object])
        #expect(weights.compactMap { $0["weightKg"] as? Double } == [65.01, 65.2])
        #expect(weights.compactMap { $0["tag"] as? String } == ["morning", "night"])
        #expect(weights.allSatisfy { Set($0.keys) == ["tag", "weightKg"] })
    }

    @Test func emptyZeroAndDisabledGoal() async throws {
        let repo = try makeRepository()
        let start = try Day("2024-02-26")
        let today = try Day("2024-03-01")
        let unknown = try start.adding(days: 1)
        let zero = try start.adding(days: 2)
        let leap = try start.adding(days: 3)
        try await repo.apply([.rule(CalorieRule(target: nil, delta: 300))], on: start, today: start)
        try await repo.apply([.mode(.include)], on: unknown, today: today)
        try await add(unknown.iso, "", to: repo, name: "未知")
        try await add(zero.iso, "0", to: repo)
        try await repo.apply([.mode(.include)], on: zero, today: today)
        try await repo.apply([.target(1500), .mode(.exclude)], on: leap, today: today)
        try await add(leap.iso, "1800", to: repo)
        try await repo.apply([.note("仅备注")], on: today, today: today)
        let export = ReviewExport(days: repo)
        let file = try await export.make(range: start...today, today: today)
        let report = try decode(file)
        let days = try #require(report["days"] as? [Object])
        try #require(days.count == 5)
        #expect(days[0]["totalKcal"] is NSNull && (days[0]["entries"] as? [Object])?.isEmpty == true)
        #expect(days[1]["mode"] as? String == "include" && days[1]["included"] as? Bool == false)
        #expect(days[2]["totalKcal"] as? Int == 0 && days[2]["targetKcal"] is NSNull)
        #expect(days[3]["grade"] as? String == "特殊场景" && days[3]["included"] as? Bool == false)
        #expect(days[4]["note"] as? String == "仅备注" && days[4]["totalKcal"] is NSNull)
        let months = try #require(report["months"] as? [Object])
        #expect(months.first?["averageKcal"] as? Int == 0 && months.last?["averageKcal"] is NSNull)
        #expect(months.compactMap { $0["includedDays"] as? Int } == [1, 0])
        let single = try await export.make(range: zero...zero, today: today)
        #expect(single.dayCount == 1 && single.weekCount == 1 && single.monthCount == 1)
    }

    @Test func independentWeeklyAverage() async throws {
        let repo = try makeRepository()
        let today = try Day("2026-12-18")
        let range = try Periods.previousWeek(today: today)
        let sample = [1830, 1725, 2680, 1810, 0, 1995, 1700]
        for (index, total) in sample.enumerated() where total > 0 {
            try await add(range.lowerBound.adding(days: index).iso, String(total), to: repo)
        }
        let export = ReviewExport(days: repo)
        for mode in [StatsMode.auto, .exclude, .auto] {
            try await repo.apply([.mode(mode)], on: Day("2026-12-09"), today: today)
            let file = try await export.make(range: range, today: today)
            let report = try decode(file)
            let days = try #require(report["days"] as? [Object])
            let used = try days.compactMap { row -> Int? in
                let entries = try #require(row["entries"] as? [Object])
                let values = entries.compactMap { $0["kcal"] as? Int }
                let sum = values.reduce(0, +)
                let included = sum > 0 && row["mode"] as? String != "exclude"
                #expect(row["included"] as? Bool == included)
                return included ? sum : nil
            }
            let average = Double(used.reduce(0, +)) / Double(used.count)
            #expect(used.count == (mode == .exclude ? 5 : 6))
            #expect(average == (mode == .exclude ? 1812 : 11740.0 / 6))
            for key in ["weeks", "months"] {
                let records = try #require(report[key] as? [Object])
                let actual = try #require(records.first?["averageKcal"] as? Double)
                #expect(abs(actual - average) < 0.000001 && records.first?["includedDays"] as? Int == used.count)
            }
        }
        let long = try await export.make(range: Day("2025-11-01")...today, today: today)
        #expect(long.monthCount == 14 && long.weekCount > 52 && long.dayCount > 365)
    }
}
