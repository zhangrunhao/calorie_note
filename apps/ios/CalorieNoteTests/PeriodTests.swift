import Testing

struct PeriodTests {
    @Test func turnOfYear() throws {
        let today = try Day("2027-01-01")
        let periods = try Periods(today: today, earliest: Day("2026-11-04"))
        #expect(periods.current.iso == "2026-12-28")
        let recent = try Day("2026-11-09")...Day("2027-01-03")
        let year = try Day("2026-11-02")...Day("2027-01-03")
        #expect(try periods.range(scope: .recent, anchor: nil) == recent)
        #expect(try periods.range(scope: .year, anchor: nil) == year)
        let previous = try periods.range(scope: .recent, anchor: Day("2025-01-01"))
        #expect(previous.lowerBound == periods.first && previous.upperBound.iso == "2026-12-27")
        #expect(try periods.range(scope: .recent, anchor: Day("2027-02-01")).upperBound.iso == "2027-01-03")
    }

    @Test func emptyOrFutureHistoryShowsOnlyCurrentWeek() throws {
        let today = try Day("2026-12-02")
        let current = try Day("2026-11-30")...Day("2026-12-06")
        for earliest in [nil, try Day("2027-01-01")] {
            let periods = try Periods(today: today, earliest: earliest)
            #expect(try periods.range(scope: .year, anchor: nil) == current)
            #expect(try periods.range(scope: .recent, anchor: nil) == current)
        }
    }

    @Test(arguments: [1, 7, 8, 9, 20, 51, 52, 53, 104, 105])
    func windowsFollowActualHistory(weeks: Int) throws {
        let current = try Day("2026-12-14")
        let first = try current.adding(days: -7 * (weeks - 1))
        let periods = try Periods(today: current.adding(days: 4), earliest: first.adding(days: 6))
        let latest = try periods.range(scope: .recent, anchor: nil)
        #expect(try current.adding(days: -7 * min(weeks - 1, 7)) == latest.lowerBound)
        #expect(try current.adding(days: 6) == latest.upperBound)
        let oldest = try periods.range(scope: .recent, anchor: first.adding(days: -7))
        #expect(oldest.lowerBound == first)
        #expect(try first.adding(days: 7 * min(weeks, 8) - 1) == oldest.upperBound)

        var end = try current.adding(days: 6)
        let lastPage = (weeks - 1) / 52
        for page in 0...lastPage {
            let range = try periods.range(scope: .year, anchor: nil, page: page)
            #expect(range.upperBound == end)
            #expect(try max(first, end.adding(days: 1 - 52 * 7)) == range.lowerBound)
            end = try range.lowerBound.adding(days: -1)
        }
        #expect(try end.adding(days: 1) == first)
        let clamped = try periods.range(scope: .year, anchor: nil, page: lastPage + 1)
        #expect(try periods.range(scope: .year, anchor: nil, page: lastPage) == clamped)
    }
}
