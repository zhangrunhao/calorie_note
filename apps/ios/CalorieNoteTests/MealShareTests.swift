import Testing

struct MealShareTests {
    @Test func strictThresholds() {
        let amounts: [Int64] = [150, 1_000, 1_001, 1_300, 1_301, 2_000, 2_100]
        let shares = amounts.map { MealShare(kcal: $0, target: 2_000) }
        #expect(shares.map { $0?.tone } == [.blue, .blue, .yellow, .yellow, .red, .red, .red])
        #expect(shares.map { $0?.fraction } == [0.075, 0.5, 0.5005, 0.65, 0.6505, 1, 1])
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
        let half = target / 2
        let upper = target / 100 * 65
        #expect(MealShare(kcal: half, target: target)?.tone == .blue)
        #expect(MealShare(kcal: half + 1, target: target)?.tone == .yellow)
        #expect(MealShare(kcal: upper, target: target)?.tone == .yellow)
        #expect(MealShare(kcal: upper + 1, target: target)?.tone == .red)
        #expect(MealShare(kcal: .max, target: 1)?.fraction == 1)
    }

    @Test func usesEffectiveTargetNotOtherMeals() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let today = try Day("2026-05-03")
        let tomorrow = try today.adding(days: 1)
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
        let entry = try await food.save(milk.draft(on: tomorrow), id: nil)
        func milkShare() async throws -> MealShare? {
            let snapshot = try await days.load(tomorrow, today: today)
            return MealShare(kcal: entry.values.kcal, target: snapshot.summary.target)
        }
        #expect(try await milkShare() == nil)
        try await days.apply([.rule(CalorieRule(target: 2_000, delta: 400))], on: today, today: today)
        let before = try await milkShare()
        #expect(before?.fraction == 0.075)
        let meal = try FoodSpec(name: "便当", kcal: 600, category: .meal)
        _ = try await food.save(meal.draft(on: tomorrow), id: nil)
        #expect(try await milkShare() == before)
        try await days.apply([.target(250)], on: tomorrow, today: today)
        let after = try await milkShare()
        #expect(after?.fraction == 0.6 && after?.tone == .yellow)
    }
}
