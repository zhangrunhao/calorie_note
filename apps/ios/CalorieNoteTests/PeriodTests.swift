import Testing

struct PeriodTests {
    @Test func turnOfYear() throws {
        let today = try Day("2027-01-01")
        let periods = try Periods(today: today, earliest: Day("2026-11-04"))
        #expect(periods.current.iso == "2026-12-28")
        let recent = try Day("2026-11-09")...Day("2027-01-03")
        let all = try Day("2026-11-02")...Day("2027-01-03")
        #expect(try periods.range(scope: .recent, anchor: nil) == recent)
        #expect(try periods.range(scope: .all, anchor: nil) == all)
        let previous = try periods.range(scope: .recent, anchor: Day("2025-01-01"))
        #expect(previous.lowerBound == periods.first && previous.upperBound.iso == "2026-12-27")
        #expect(try periods.range(scope: .recent, anchor: Day("2027-02-01")).upperBound.iso == "2027-01-03")
    }

    @Test func shortHistoryStillShowsEightWeeks() throws {
        let today = try Day("2026-12-02")
        let periods = try Periods(today: today, earliest: Day("2027-01-01"))
        let current = try Day("2026-11-30")...Day("2026-12-06")
        #expect(try periods.range(scope: .all, anchor: nil) == current)
        #expect(try periods.range(scope: .recent, anchor: nil).lowerBound.iso == "2026-10-12")
    }
}
