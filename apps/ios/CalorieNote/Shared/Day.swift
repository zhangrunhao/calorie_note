import Foundation

/// A civil date, not an instant. Calendar arithmetic uses UTC to avoid DST gaps.
struct Day: Hashable, Comparable, Sendable {
    struct Invalid: Error {}

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    let iso: String
    let year: Int
    let month: Int
    let day: Int

    private init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
        iso = String(format: "%04d-%02d-%02d", year, month, day)
    }

    init(_ iso: String) throws {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard iso.utf8.count == 10, parts.count == 3,
              let year = Int(parts[0]), (1...9999).contains(year),
              let month = Int(parts[1]), let day = Int(parts[2]) else { throw Invalid() }
        self.init(year: year, month: month, day: day)
        guard self.iso == iso, let date, Self.local(date, zone: .gmt) == self else { throw Invalid() }
    }

    static func local(_ instant: Date, zone: TimeZone) -> Day {
        var calendar = Self.calendar
        calendar.timeZone = zone
        return Day(year: calendar.component(.year, from: instant),
                   month: calendar.component(.month, from: instant),
                   day: calendar.component(.day, from: instant))
    }

    private var date: Date? {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    func adding(days: Int) throws -> Day {
        guard let date, let next = Self.calendar.date(byAdding: .day, value: days, to: date),
              Self.calendar.component(.era, from: next) == 1,
              Self.calendar.component(.year, from: next) <= 9999 else { throw Invalid() }
        return Self.local(next, zone: .gmt)
    }

    var monthStart: Day { Day(year: year, month: month, day: 1) }

    var monthRange: ClosedRange<Day> {
        get throws {
            guard let date, let range = Self.calendar.range(of: .day, in: .month, for: date) else { throw Invalid() }
            return monthStart...Day(year: year, month: month, day: range.upperBound - 1)
        }
    }

    var mondayIndex: Int {
        guard let date else { return 0 }
        return (Self.calendar.component(.weekday, from: date) + 5) % 7
    }

    func adjacentMonth(_ offset: Int) throws -> Day {
        guard let start = monthStart.date,
              let next = Self.calendar.date(byAdding: .month, value: offset, to: start),
              Self.calendar.component(.era, from: next) == 1,
              Self.calendar.component(.year, from: next) <= 9999 else { throw Invalid() }
        return Self.local(next, zone: .gmt)
    }

    static func < (lhs: Day, rhs: Day) -> Bool { lhs.iso < rhs.iso }
}
