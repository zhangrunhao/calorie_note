import Foundation
import Testing

struct PeriodTests {
    @Test func turnOfYear() throws {
        let anchor = try Day("2027-01-01")
        for (period, size) in [(Period.day, 7), (.week, 8), (.month, 12)] {
            let current = try Periods.windows(period, anchor: anchor)
            try #require(current.count == size)
            let older = try Periods.windows(period, anchor: anchor, page: 1)
            let newer = try Periods.windows(period, anchor: anchor, page: -1)
            #expect(try older.last?.upperBound.adding(days: 1) == current.first?.lowerBound)
            #expect(try current.last?.upperBound.adding(days: 1) == newer.first?.lowerBound)
            #expect(current.last?.contains(anchor) == true)
        }
        let week = try Periods.windows(.week, anchor: anchor).last
        #expect(week?.lowerBound.iso == "2026-12-28" && week?.upperBound.iso == "2027-01-03")
        let days = try Periods.windows(.day, anchor: anchor)
        #expect(days.first?.lowerBound.iso == "2026-12-26" && days.last?.upperBound == anchor)
        let months = try Periods.windows(.month, anchor: anchor)
        #expect(months.first?.lowerBound.iso == "2026-02-01" && months.last?.upperBound.iso == "2027-01-31")
        #expect(throws: Day.Invalid.self) { try Periods.windows(.month, anchor: Day("0001-01-01")) }
        #expect(throws: Day.Invalid.self) { try Periods.windows(.day, anchor: Day("9999-12-31"), page: -1) }
    }

    @Test func clippedPeriods() throws {
        let range = try Day("2024-01-31")...Day("2025-02-02")
        let months = try Periods.intersections(in: range, by: .month)
        try #require(months.count == 14)
        #expect(months[0] == range.lowerBound...range.lowerBound)
        #expect(months[1].upperBound.iso == "2024-02-29")
        #expect(months[13].upperBound == range.upperBound)
        let crossing = try Day("2026-01-31")...Day("2026-02-01")
        #expect(try Periods.intersections(in: crossing, by: .week) == [crossing])
        let last = try Day("9999-12-31")
        for period in Period.allCases {
            #expect(try Periods.intersections(in: last...last, by: period) == [last...last])
        }
    }

    @Test func pointsAndGaps() throws {
        let start = try Day("2026-12-07")
        let today = try start.adding(days: 5)
        let totals: [Int64?] = [1000, 3000, 1001, nil, 0, 500, nil]
        let summaries = try totals.enumerated().map { index, total in
            let facts = DayFacts(day: try start.adding(days: index), kcals: [total],
                                 target: index == 1 ? nil : 2000, delta: 500, mode: index == 1 ? .exclude : .auto)
            return CalorieEngine.evaluate(facts, today: today)
        }
        let rows = try CalorieSeries.rows(summaries, by: .day)
        try #require(rows.count == 7)
        #expect(rows.map(\.point) == [.solid, .hollow, .solid, .missing, .hollow, .hollow, .missing])
        #expect(rows[1].value == 3000 && rows[1].segment == nil && rows[4].value == 0)
        #expect(rows[0].segment != rows[2].segment && rows[0].targetSegment != rows[2].targetSegment)
        #expect(rows[1].targetSegment == nil && rows[2].targetSegment == rows[6].targetSegment)
        for unit in [Period.week, .month] {
            let row = try #require(CalorieSeries.rows(summaries, by: unit).first)
            #expect(row.value == 1000.5 && row.count == 2 && row.target == nil && row.targetSegment == nil)
        }
    }

    @Test func weightedByDays() throws {
        let anchor = try Day("2026-12-06")
        let today = try anchor.adding(days: 3)
        let meals: [Int: [Int64?]] = [0: [900, nil], 1: [0], 2: [3000]]
        let summaries = try (0..<12).map { index in
            let facts = DayFacts(day: try anchor.adding(days: index), kcals: meals[index] ?? [],
                                 target: nil, delta: nil, mode: index == 1 ? .include : .auto)
            return CalorieEngine.evaluate(facts, today: today)
        }
        let weeks = try CalorieSeries.rows(summaries, by: .week)
        #expect(weeks.map(\.count) == [1, 2, 0])
        #expect(weeks.last?.value == nil && weeks.last?.point == .missing)
        let month = try #require(CalorieSeries.rows(summaries, by: .month).first)
        #expect(month.count == 3 && month.value == 1300)
    }
}
