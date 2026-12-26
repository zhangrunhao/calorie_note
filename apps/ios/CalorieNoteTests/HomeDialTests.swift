import Foundation
import Testing

struct HomeDialTests {
    private func summary(_ kcals: [Int64?], target: Int64? = 1800, delta: Int64? = 400) throws -> DaySummary {
        let day = try Day("2026-12-18")
        let facts = DayFacts(day: day, kcals: kcals, target: target, delta: delta, mode: .auto)
        return CalorieEngine.evaluate(facts, today: day)
    }

    @Test func dialBoundaries() throws {
        let results = try [1280, 1800, 1980, 2200].map { try summary([$0]) }
        #expect(results.map(\.balance) == [520, 0, -180, -400])
        #expect(results.map(\.level) == [.green, .green, .yellow, .red])
        let under = try #require(HomeDial(summary: results[0]))
        #expect(abs(under.base - 1280.0 / 1800) < 1e-9 && under.excess == 0)
        let atGoal = try #require(HomeDial(summary: results[1]))
        #expect(atGoal.base == 1 && atGoal.excess == 0)
        let over = try #require(HomeDial(summary: results[2]))
        #expect(abs(over.excess - 180.0 / 1980) < 1e-9)
        #expect(abs(over.base + over.excess - 1) < 1e-9)
        let huge = try #require(HomeDial(summary: summary([.max, .max], target: .max)))
        #expect(huge.base == 0.5 && huge.excess == 0.5)
    }

    @Test func mixedMealsKeepBalanceAndGrade() throws {
        let partial = try summary([2355, nil], target: 2200, delta: 600)
        #expect(partial.known == 2355 && partial.unknown == 1)
        #expect(partial.level == .yellow && partial.balance == -155)
        let dial = try #require(HomeDial(summary: partial))
        #expect(abs(dial.base - 2200.0 / 2355) < 1e-9)
        #expect(abs(dial.excess - 155.0 / 2355) < 1e-9)
    }

    @Test func missingAndZero() throws {
        for meals: [Int64?] in [[], [nil], [0], [0, nil]] {
            let result = try summary(meals, target: 2200)
            #expect(result.homeIntake == 0 && result.homeBalance == 2200)
            #expect(result.level == (meals.isEmpty ? nil : .green))
            #expect((result.balance == nil) == meals.isEmpty)
            #expect((result.known == nil) == meals.isEmpty)
            let noGoal = try summary(meals, target: nil)
            #expect(noGoal.homeIntake == 0 && noGoal.homeBalance == nil && noGoal.level == nil)
            for day in [result, noGoal] {
                let zero = try #require(HomeDial(summary: day))
                #expect(zero.base == 0 && zero.excess == 0 && !zero.roundedEnd)
            }
        }
        #expect(try HomeDial(summary: summary([200], target: nil)) == nil)
        #expect(try HomeDial(summary: summary([200], target: 0)) == nil)
        let ungraded = try summary([1980], delta: nil)
        #expect(ungraded.balance == -180 && ungraded.level == nil)
        let dial = try #require(HomeDial(summary: ungraded))
        #expect(dial.excess > 0)
    }

    @Test func endpointsAndTicks() throws {
        #expect(HomeDial.ticks.count == 17)
        #expect(HomeDial.ticks.filter(HomeDial.isLongTick) == [0, 4, 8, 12, 16])
        for kcal: Int64 in [1, 800, 2199, 2200, 2201, 2799, 2800] {
            let day = try summary([kcal, nil], target: 2200, delta: 600)
            let dial = try #require(HomeDial(summary: day))
            #expect(day.homeBalance == Decimal(2200 - kcal))
            #expect(dial.roundedEnd == (kcal < 2200))
            let scale = Double(max(kcal, 2200))
            #expect(abs(dial.base - Double(min(kcal, 2200)) / scale) < 1e-12)
            #expect(abs(dial.excess - Double(max(0, kcal - 2200)) / scale) < 1e-12)
        }
    }
}
