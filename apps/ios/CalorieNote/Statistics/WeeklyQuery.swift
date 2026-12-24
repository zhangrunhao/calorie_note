import GRDB

struct WeeklyResult: Sendable {
    let periods: Periods
    let range: ClosedRange<Day>
    let rows: [WeeklyRow]
    let axes: WeeklyAxes
    let hasSamples: Bool

    init(periods: Periods, range: ClosedRange<Day>, rows: [WeeklyRow]) {
        self.periods = periods
        self.range = range
        self.rows = rows
        axes = WeeklyAxes(rows: rows)
        hasSamples = rows.contains(where: \.hasSample)
    }
}

extension DayRepository {
    func weekly(scope: WeeklyScope, anchor: Day?, page: Int = 0, today: Day) async throws -> WeeklyResult {
        try await queue.read { database in
            let earliest = try String.fetchOne(database, sql: """
                SELECT MIN(first_day) FROM (
                    SELECT MIN(record_date) AS first_day FROM food_entries WHERE deleted_at IS NULL
                    UNION ALL SELECT MIN(record_date) FROM weight_entries WHERE deleted_at IS NULL
                    UNION ALL SELECT MIN(record_date) FROM daily_details
                )
                """)
            let periods = try Periods(today: today, earliest: earliest.map { try Day($0) })
            let range = try periods.range(scope: scope, anchor: anchor, page: page)
            var rows: [WeeklyRow] = []
            var start = range.lowerBound
            // Carry adjacent weight segments across the two halves of a year page.
            while start <= range.upperBound {
                try Task.checkCancellation()
                let end = min((try? start.adding(days: 26 * 7 - 1)) ?? range.upperBound, range.upperBound)
                let batch = try Self.weeklyBatch(in: start...end, today: today,
                                                 previousSegment: rows.last?.weightSegment, db: database)
                rows.append(contentsOf: batch)
                if end == range.upperBound { break }
                start = try end.adding(days: 1)
            }
            return WeeklyResult(periods: periods, range: range, rows: rows)
        }
    }

    // A calendar can stay open across midnight even when its week leaves the visible window.
    func weekSummary(starting monday: Day, today: Day) async throws -> WeeklyRow {
        try await queue.read { database in
            let range = try monday...monday.adding(days: 6)
            let rows = try Self.weeklyBatch(in: range, today: today, previousSegment: nil, db: database)
            guard let week = rows.first else { throw Day.Invalid() }
            return week
        }
    }

    private static func weeklyBatch(in range: ClosedRange<Day>, today: Day, previousSegment: Day?,
                                    db database: Database) throws -> [WeeklyRow] {
        let weights = try WeightRepository.entries(in: range, db: database)
        let hasFood = try Bool.fetchOne(database, sql: """
            SELECT EXISTS(SELECT 1 FROM food_entries WHERE deleted_at IS NULL AND record_date BETWEEN ? AND ?)
            """, arguments: [range.lowerBound.iso, range.upperBound.iso])
        let days = hasFood == true ? try summaries(in: range, today: today, db: database).map(\.summary) : []
        return try WeeklySeries.rows(in: range, days: days, weights: weights, previousSegment: previousSegment)
    }
}
