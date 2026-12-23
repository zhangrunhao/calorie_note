enum WeeklyScope: Hashable, Sendable {
    case all, recent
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

    // A nil anchor follows the current week across midnight. Older windows stay pinned.
    func range(scope: WeeklyScope, anchor: Day?) throws -> ClosedRange<Day> {
        let last = try current.adding(days: 6)
        if scope == .all { return first...last }
        let latestStart = try current.adding(days: -49)
        let requested = try anchor.map { try Self.monday($0) } ?? latestStart
        let start = min(latestStart, max(first, requested))
        return try start...start.adding(days: 55)
    }
}
