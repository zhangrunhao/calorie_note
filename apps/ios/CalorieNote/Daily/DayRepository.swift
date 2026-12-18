import GRDB

struct DaySnapshot: Sendable {
    let entries: [FoodEntry]
    let summary: DaySummary
}

struct DayRepository: Sendable {
    let queue: DatabaseQueue
    let food: FoodRepository

    func load(_ day: Day, today: Day) async throws -> DaySnapshot {
        try await queue.read { database in
            let entries = try food.entries(on: day, db: database)
            let detail = try Row.fetchOne(database, sql: """
                SELECT target_override_kcal, calorie_stats_mode FROM daily_details WHERE record_date=?
                """, arguments: [day.iso])
            // A NULL target on the latest rule disables the default; don't skip it.
            let rule = try Row.fetchOne(database, sql: """
                SELECT target_kcal, threshold_delta_kcal FROM calorie_rules
                WHERE effective_date <= ? ORDER BY effective_date DESC LIMIT 1
                """, arguments: [day.iso])
            let single = detail.flatMap { $0["target_override_kcal"] as Int64? }
            let fallback = rule.flatMap { $0["target_kcal"] as Int64? }
            let facts = DayFacts(
                day: day, kcals: entries.map(\.values.kcal), target: single ?? fallback,
                delta: rule?["threshold_delta_kcal"],
                mode: detail.flatMap { StatsMode(rawValue: $0["calorie_stats_mode"]) } ?? .auto)
            return DaySnapshot(entries: entries, summary: CalorieEngine.evaluate(facts, today: today))
        }
    }
}
