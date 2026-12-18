import Foundation
import Testing

struct DayTests {
    @Test func civilDay() throws {
        for invalid in ["2025-02-29", "2026-2-3", "2024-04-31", "0000-01-01", "2026-12-18 "] {
            #expect(throws: Day.Invalid.self) { try Day(invalid) }
        }
        let leap = try Day("2024-02-29")
        let next = try leap.adding(days: 1)
        #expect(next.iso == "2024-03-01")
        #expect(next > leap)
        let instant = try Date("2025-12-31T20:00:00Z", strategy: .iso8601)
        let east = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let west = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let saved = Day.local(instant, zone: east)
        #expect(saved.iso == "2026-01-01")
        #expect(Day.local(instant, zone: west).iso == "2025-12-31")
        #expect(saved.iso == "2026-01-01")
    }

    @Test func daylightSavingDoesNotChangeDaySteps() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let before = try Date("2026-11-01T07:30:00Z", strategy: .iso8601)
        let tomorrow = try Day.local(before, zone: zone).adding(days: 1)
        #expect(tomorrow.iso == "2026-11-02")
    }
}
