import Foundation
import GRDB

struct DaySnapshot: Sendable {
    let entries: [FoodEntry]
    let summary: DaySummary
    var detail = DayDetail()
    var todayTarget: Int64?
    var weights: [WeightEntry] = []
    var previousWeight: Decimal?
    var weightComparison: WeightComparison? {
        WeightComparison(grams: primaryWeight?.grams, previousWeight: previousWeight)
    }
    var primaryWeight: WeightEntry? { weights.primaryWeight }
}

struct DayRepository: Sendable {
    let queue: DatabaseQueue
    let food: FoodRepository
    private let now: @Sendable () -> Int64

    init(queue: DatabaseQueue, food: FoodRepository,
         now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) }) {
        self.queue = queue
        self.food = food
        self.now = now
    }

    func load(_ day: Day, today: Day) async throws -> DaySnapshot {
        try await queue.read { database in
            let entries = try food.entries(on: day, db: database)
            let (detail, rule) = try settings(on: day, db: database)
            let (current, defaults) = day == today ? (detail, rule) : try settings(on: today, db: database)
            let facts = detail.facts(on: day, kcals: entries.map(\.values.kcal), rule: rule)
            return try DaySnapshot(entries: entries, summary: CalorieEngine.evaluate(facts, today: today),
                                   detail: detail, todayTarget: current.target ?? defaults?.target,
                                   weights: WeightRepository.entries(on: day, db: database),
                                   previousWeight: previousWeight(on: day, db: database))
        }
    }

    private func previousWeight(on day: Day, db database: Database) throws -> Decimal? {
        // Only date arithmetic can fall outside Day's domain; database errors must still propagate.
        guard let monday = try? Periods.monday(day), let end = try? monday.adding(days: -1) else { return nil }
        let start = try (try? monday.adding(days: -7)) ?? Day("0001-01-01")
        return try WeightRepository.entries(in: start...end, db: database).averageWeight.kilograms
    }

    func rise(after entry: FoodEntry, today: Day) async throws -> Level? {
        guard entry.values.day == today else { return nil }
        return try await queue.read { database in
            let entries = try food.entries(on: today, db: database)
            let (detail, rule) = try settings(on: today, db: database)
            let facts = detail.facts(on: today, kcals: entries.map(\.values.kcal), rule: rule)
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

    private func settings(on day: Day, db database: Database) throws -> (DayDetail, CalorieRule?) {
        let row = try Row.fetchOne(database, sql: "SELECT * FROM daily_details WHERE record_date=?",
                                   arguments: [day.iso])
        return try (Self.detail(row), Self.version(on: day, db: database))
    }

    static func detail(_ row: Row?) throws -> DayDetail {
        guard let row else { return DayDetail() }
        guard let mode = StatsMode(rawValue: row["calorie_stats_mode"]) else { throw CocoaError(.coderReadCorrupt) }
        return DayDetail(note: row["note"], sleep: row["sleep_quality"], workout: row["workout_note"],
                         target: row["target_override_kcal"], mode: mode)
    }

    static func version(on day: Day, db database: Database) throws -> CalorieRule? {
        // A NULL target on the latest rule disables the default; don't skip it.
        try Row.fetchOne(database, sql: """
            SELECT target_kcal, threshold_delta_kcal FROM calorie_rules
            WHERE effective_date <= ? ORDER BY effective_date DESC LIMIT 1
            """, arguments: [day.iso]).map(rule)
    }

    static func rule(_ row: Row) -> CalorieRule {
        CalorieRule(target: row["target_kcal"], delta: row["threshold_delta_kcal"])
    }

    func apply(_ change: DayChange, on day: Day) async throws {
        try await queue.write { database in
            let stamp = now()
            // Only these column names can reach SQL. Never write back a stale copy of another field.
            let (column, value): (String, (any DatabaseValueConvertible)?) = switch change {
            case .note(let text): ("note", text.flatMap(FoodDraft.nonBlank))
            case .sleep(let score): ("sleep_quality", score)
            case .mode(let mode): ("calorie_stats_mode", mode.rawValue)
            }
            guard let value else {
                // Clearing an already empty field must not create a record on an otherwise blank day.
                try database.execute(sql: """
                    UPDATE daily_details SET \(column)=NULL, updated_at=?
                    WHERE record_date=? AND \(column) IS NOT NULL
                    """, arguments: [stamp, day.iso])
                return
            }
            try database.execute(sql: """
                INSERT INTO daily_details(record_date,created_at,updated_at,\(column)) VALUES (?,?,?,?)
                ON CONFLICT(record_date) DO UPDATE SET updated_at=excluded.updated_at,\(column)=excluded.\(column)
                WHERE daily_details.\(column) IS NOT excluded.\(column)
                """, arguments: [day.iso, stamp, stamp, value])
        }
    }

    func changeGoal(_ change: GoalChange, today: Day) async throws {
        let target: Int64?
        switch change {
        case .save(let value):
            guard value > 0 else { throw GoalChange.Invalid() }
            target = value
        case .cancel: target = nil
        }
        try await queue.write { database in
            let stamp = now()
            let delta = try Self.version(on: today, db: database)?.delta
            try database.execute(sql: """
                UPDATE daily_details SET target_override_kcal=NULL, updated_at=?
                WHERE record_date >= ? AND target_override_kcal IS NOT NULL
                """, arguments: [stamp, today.iso])
            // An imported ledger or a time zone change can leave later rule versions.
            // Preserve their thresholds, but don't let an obsolete goal take effect again.
            try database.execute(sql: """
                UPDATE calorie_rules SET target_kcal=?, updated_at=?
                WHERE effective_date > ? AND target_kcal IS NOT ?
                """, arguments: [target, stamp, today.iso, target])
            // Cancelling a legacy override alone must not invent a historical threshold.
            guard target != nil || delta != nil else { return }
            try database.execute(sql: """
                INSERT INTO calorie_rules(effective_date,target_kcal,threshold_delta_kcal,created_at,updated_at)
                VALUES (?,?,?,?,?) ON CONFLICT(effective_date) DO UPDATE SET target_kcal=excluded.target_kcal,
                    updated_at=excluded.updated_at
                """, arguments: [today.iso, target, delta ?? 600, stamp, stamp])
        }
    }
}
