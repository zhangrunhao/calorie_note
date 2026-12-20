import GRDB

struct CalendarDay: Sendable, Identifiable {
    let summary: DaySummary
    let detail: DayDetail
    var hasNote: Bool { detail.hasNote }
    var id: Day { summary.day }
}

extension DayRepository {
    func summaries(in range: ClosedRange<Day>, today: Day) async throws -> [CalendarDay] {
        try await queue.read { database in
            try Self.summaries(in: range, today: today, db: database)
        }
    }

    static func summaries(in range: ClosedRange<Day>, today: Day, db database: Database) throws -> [CalendarDay] {
        let bounds: StatementArguments = [range.lowerBound.iso, range.upperBound.iso]
        var kcals: [String: [Int64?]] = [:]
        let entries = try Row.fetchCursor(database, sql: """
            SELECT record_date, kcal FROM food_entries
            WHERE deleted_at IS NULL AND record_date BETWEEN ? AND ?
            """, arguments: bounds)
        while let row = try entries.next() {
            kcals[row["record_date"], default: []].append(row["kcal"] as Int64?)
        }
        var details: [String: DayDetail] = [:]
        for row in try Row.fetchAll(database, sql: "SELECT * FROM daily_details WHERE record_date BETWEEN ? AND ?",
                                    arguments: bounds) {
            details[row["record_date"]] = try detail(row)
        }
        // Start with the rule already in force (including a disabled default), then advance in date order.
        var current = try version(on: range.lowerBound, db: database)?.value
        var changes: [String: CalorieRule] = [:]
        for row in try Row.fetchAll(database, sql: """
            SELECT * FROM calorie_rules WHERE effective_date > ? AND effective_date <= ?
            """, arguments: bounds) {
            changes[row["effective_date"]] = rule(row)
        }
        var result: [CalendarDay] = []
        var day = range.lowerBound
        while true {
            if let rule = changes[day.iso] { current = rule }
            let detail = details[day.iso] ?? DayDetail()
            let facts = detail.facts(on: day, kcals: kcals[day.iso] ?? [], rule: current)
            result.append(CalendarDay(summary: CalorieEngine.evaluate(facts, today: today), detail: detail))
            if day == range.upperBound { return result }
            day = try day.adding(days: 1)
        }
    }
}
