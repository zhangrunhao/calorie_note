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

    @Test func partialProgressUsesKnownCaloriesWithoutBalance() throws {
        let partial = try summary([2355, nil], target: 2200, delta: 600)
        #expect(partial.known == 2355 && partial.unknown == 1)
        #expect(partial.level == .yellow && partial.balance == nil)
        let dial = try #require(HomeDial(summary: partial))
        #expect(abs(dial.base - 2200.0 / 2355) < 1e-9)
        #expect(abs(dial.excess - 155.0 / 2355) < 1e-9)
    }

    @Test func missingAndZero() throws {
        #expect(try HomeDial(summary: summary([])) == nil)
        #expect(try HomeDial(summary: summary([nil])) == nil)
        #expect(try HomeDial(summary: summary([200], target: nil)) == nil)
        #expect(try HomeDial(summary: summary([200], target: 0)) == nil)
        let zero = try #require(HomeDial(summary: summary([0])))
        #expect(zero.base == 0 && zero.excess == 0)
        let partial = try summary([0, nil])
        #expect(HomeDial(summary: partial) != nil && partial.balance == nil && partial.level == .green)
        let ungraded = try summary([1980], delta: nil)
        #expect(ungraded.balance == -180 && ungraded.level == nil)
        let dial = try #require(HomeDial(summary: ungraded))
        #expect(dial.excess > 0)
    }
}
