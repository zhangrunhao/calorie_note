import Foundation
import Testing

struct WeeklySeriesTests {
    @Test func gramTotalCanExceedInt64() throws {
        let monday = try Day("2026-12-14")
        let grams = Int64.max - 7
        let samples = try (0..<2).map { offset in
            WeightEntry(id: UUID(), day: try monday.adding(days: offset), grams: grams,
                        tag: nil, createdAt: 1, updatedAt: 1)
        }
        let rows = try WeeklySeries.rows(in: monday...monday.adding(days: 6), days: [], weights: samples)
        #expect(rows.first?.weight == Decimal(grams) / 1000 && rows.first?.weightDays == 2)
    }

    @Test func independentSamplesAndWeightSegments() throws {
        let start = try Day("2026-11-30")
        let end = try start.adding(days: 34)
        let days = try (0..<3).map { index in
            let facts = DayFacts(day: try start.adding(days: index), kcals: [Int64(800 + index), nil],
                                 target: nil, delta: nil, mode: .auto)
            return CalorieEngine.evaluate(facts, today: end)
        }
        let weights = try [3, 4, 8, 21].map { offset in
            WeightEntry(id: UUID(), day: try start.adding(days: offset), grams: 60000 + Int64(offset * 10),
                        tag: nil, createdAt: 1, updatedAt: 1)
        }
        let rows = try WeeklySeries.rows(in: start...end, days: days, weights: weights)
        try #require(rows.count == 5)
        #expect(rows[0].range.upperBound.iso == "2026-12-06")
        #expect(rows[0].calories == 801 && rows[0].calorieDays == 3)
        #expect(rows[0].weight == Decimal(60035) / 1000 && rows[0].weightDays == 2)
        #expect(rows[1].calories == nil && rows[1].weightSegment == start)
        #expect(rows[2].weightSegment == nil && !rows[2].hasSample)
        #expect(rows[3].weightSegment == rows[3].id && rows[3].weightDays == 1)
        #expect(rows[4].weight == nil && rows[4].weightDays == 0)
        #expect(rows[4].id.iso == "2026-12-28" && rows[4].range.upperBound.iso == "2027-01-03")
    }

    @Test func separateAxesPreserveSmallWeightChangesAndLargeCalories() throws {
        let start = try Day("2026-12-14")
        let end = try start.adding(days: 6)
        let facts = DayFacts(day: start, kcals: [.max, .max], target: nil, delta: nil, mode: .auto)
        let weight = WeightEntry(id: UUID(), day: start, grams: 61000, tag: nil, createdAt: 0, updatedAt: 0)
        let rows = try WeeklySeries.rows(in: start...end, days: [CalorieEngine.evaluate(facts, today: end)],
                                         weights: [weight])
        let axes = WeeklyAxes(rows: rows)
        #expect(axes.calories.lowerBound == 0 && axes.calories.upperBound >= Decimal(Int64.max) * 2)
        #expect(axes.weight.lowerBound < 61 && axes.weight.upperBound > 61)
        #expect(axes.weight.upperBound - axes.weight.lowerBound <= 3)
    }
}
