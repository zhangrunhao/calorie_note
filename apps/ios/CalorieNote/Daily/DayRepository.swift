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
            let (entries, facts) = try read(day, db: database)
            return DaySnapshot(entries: entries, summary: CalorieEngine.evaluate(facts, today: today))
        }
    }

    func rise(after entry: FoodEntry, today: Day) async throws -> Level? {
        guard entry.values.day == today else { return nil }
        return try await queue.read { database in
            let (entries, facts) = try read(today, db: database)
            guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return nil }
            var priorKcals = facts.kcals
            priorKcals.remove(at: index)
            let prior = DayFacts(day: today, kcals: priorKcals, target: facts.target,
                                 delta: facts.delta, mode: facts.mode)
            let before = CalorieEngine.evaluate(prior, today: today)
            let after = CalorieEngine.evaluate(facts, today: today)
            return CalorieEngine.rise(before: before, after: after, today: today)
        }
    }

    private func read(_ day: Day, db database: Database) throws -> (entries: [FoodEntry], facts: DayFacts) {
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
        return (entries, facts)
    }
}
