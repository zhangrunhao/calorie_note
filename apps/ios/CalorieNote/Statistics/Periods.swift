enum Period: String, CaseIterable, Sendable {
    case day, week, month
}

enum Periods {
    /// Positive pages move into the past. Every page contains whole calendar periods.
    static func range(_ period: Period, anchor: Day, page: Int = 0) throws -> ClosedRange<Day> {
        switch period {
        case .day:
            let end = try anchor.adding(days: -7 * page)
            return try end.adding(days: -6)...end
        case .week:
            let monday = try anchor.adding(days: -anchor.mondayIndex - 56 * page)
            return try monday.adding(days: -49)...monday.adding(days: 6)
        case .month:
            let month = try anchor.adjacentMonth(-12 * page)
            return try month.adjacentMonth(-11)...month.monthRange.upperBound
        }
    }

    static func windows(_ period: Period, anchor: Day, page: Int = 0) throws -> [ClosedRange<Day>] {
        try intersections(in: range(period, anchor: anchor, page: page), by: period)
    }

    static func previousWeek(today: Day) throws -> ClosedRange<Day> {
        let sunday = try today.adding(days: -today.mondayIndex - 1)
        return try sunday.adding(days: -6)...sunday
    }

    /// Also used for export, where either end may fall inside a period.
    static func intersections(in range: ClosedRange<Day>, by period: Period) throws -> [ClosedRange<Day>] {
        var start = range.lowerBound
        var result: [ClosedRange<Day>] = []
        while true {
            let end: Day
            switch period {
            case .day: end = start
            case .week:
                // The final Sunday may be outside the representable years.
                let sunday = try? start.adding(days: 6 - start.mondayIndex)
                end = min(sunday ?? range.upperBound, range.upperBound)
            case .month: end = try min(start.monthRange.upperBound, range.upperBound)
            }
            result.append(start...end)
            if end == range.upperBound { return result }
            start = try end.adding(days: 1)
        }
    }
}
