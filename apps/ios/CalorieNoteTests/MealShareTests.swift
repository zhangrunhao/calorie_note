import Testing

struct MealShareTests {
    @Test func strictThresholds() {
        let amounts: [Int64] = [150, 800, 801, 1_200, 1_201, 2_000, 2_100]
        let shares = amounts.map { MealShare(kcal: $0, target: 2_000) }
        #expect(shares.map { $0?.tone } == [.blue, .blue, .yellow, .yellow, .red, .red, .red])
        #expect(shares.map { $0?.fraction } == [0.075, 0.4, 0.4005, 0.6, 0.6005, 1, 1])
    }

    @Test func noFillWithoutPositiveAmountAndTarget() {
        let empty: [Int64?] = [nil, 0, -1]
        for value in empty {
            #expect(MealShare(kcal: value, target: 2_000) == nil)
            #expect(MealShare(kcal: 150, target: value) == nil)
        }
    }

    @Test func exactThresholdsAtLargeValues() {
        let target: Int64 = 9_000_000_000_000_000_000
        let lower = target / 100 * 40
        let upper = target / 100 * 60
        #expect(MealShare(kcal: lower, target: target)?.tone == .blue)
        #expect(MealShare(kcal: lower + 1, target: target)?.tone == .yellow)
        #expect(MealShare(kcal: upper, target: target)?.tone == .yellow)
        #expect(MealShare(kcal: upper + 1, target: target)?.tone == .red)
        #expect(MealShare(kcal: .max, target: 1)?.fraction == 1)
    }

    @Test func fadeStaysWithinRightTip() {
        #expect(MealShare.fadeStart(for: 300) == 282)
        #expect(MealShare.fadeStart(for: 20) == 15)
        #expect(MealShare.fadeStart(for: 1) == 0.75)
    }

    @Test func usesEffectiveTargetNotOtherMeals() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let yesterday = try Day("2026-05-03")
        let today = try yesterday.adding(days: 1)
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        let entry = try await food.save(milk.draft(on: today), id: nil)
        func milkShare(on day: Day) async throws -> MealShare? {
            let snapshot = try await days.load(day, today: today)
            let milkEntry = try #require(snapshot.entries.first { $0.id == entry.id })
            return MealShare(kcal: milkEntry.values.kcal, target: snapshot.summary.target)
        }
        #expect(try await milkShare(on: today) == nil)
        try await days.changeGoal(.save(2_000), today: yesterday)
        let before = try await milkShare(on: today)
        #expect(before?.fraction == 0.075)
        let meal = try FoodSpec(name: "便当", kcal: 600, category: .meal)
        _ = try await food.save(meal.draft(on: today), id: nil)
        #expect(try await milkShare(on: today) == before)
        try await days.changeGoal(.save(250), today: today)
        let after = try await milkShare(on: today)
        #expect(after?.fraction == 0.6 && after?.tone == .yellow)

        var draft = FoodDraft(entry: entry)
        draft.kcalText = "200"
        _ = try await food.save(draft, id: entry.id)
        let edited = try await milkShare(on: today)
        #expect(edited?.fraction == 0.8 && edited?.tone == .red)
        draft.day = yesterday
        _ = try await food.save(draft, id: entry.id)
        let moved = try await milkShare(on: yesterday)
        #expect(moved?.fraction == 0.1 && moved?.tone == .blue)
        try await days.changeGoal(.cancel, today: today)
        #expect(try await milkShare(on: yesterday) == moved)
        draft.day = today
        _ = try await food.save(draft, id: entry.id)
        #expect(try await milkShare(on: today) == nil)
    }
}
