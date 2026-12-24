enum WeeklyScope: Hashable, Sendable {
    case year, recent
}

struct Periods: Sendable {
    let first: Day
    let current: Day

    init(today: Day, earliest: Day?) throws {
        current = try Self.monday(today)
        first = try Self.monday(min(earliest ?? today, today))
    }

    static func monday(_ day: Day) throws -> Day {
        try day.adding(days: -day.mondayIndex)
    }

    // Pages count backwards from this week, even when the oldest page is truncated.
    func yearPage(_ requested: Int) -> (index: Int, end: Day) {
        var index = 0
        var end = current
        while index < requested, let previous = try? end.adding(days: -52 * 7), previous >= first {
            index += 1
            end = previous
        }
        return (index, end)
    }

    func range(scope: WeeklyScope, anchor: Day?, page: Int = 0) throws -> ClosedRange<Day> {
        switch scope {
        case .year:
            let end = yearPage(page).end
            let start = max(first, (try? end.adding(days: -51 * 7)) ?? first)
            return try start...end.adding(days: 6)
        case .recent:
            let latest = max(first, (try? current.adding(days: -7 * 7)) ?? first)
            let requested = try anchor.map(Self.monday) ?? latest
            let start = min(latest, max(first, requested))
            let end = start == latest ? current : try start.adding(days: 7 * 7)
            return try start...end.adding(days: 6)
        }
    }
}
