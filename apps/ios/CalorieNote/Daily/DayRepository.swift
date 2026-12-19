import Foundation
import GRDB

struct DaySnapshot: Sendable {
    let entries: [FoodEntry]
    let summary: DaySummary
    var detail = DayDetail()
    var version: RuleVersion?
    var defaults: CalorieRule?
    var weights: [WeightEntry] = []
    var defaultWeightTag: WeightTag = .morning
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
            let (detail, version) = try settings(on: day, db: database)
            let defaults = day == today ? version : try Self.version(on: today, db: database)
            let facts = detail.facts(on: day, kcals: entries.map(\.values.kcal), rule: version?.value)
            return try DaySnapshot(entries: entries, summary: CalorieEngine.evaluate(facts, today: today),
                                   detail: detail, version: version, defaults: defaults?.value,
                                   weights: WeightRepository.entries(on: day, db: database),
                                   defaultWeightTag: WeightRepository.defaultTag(db: database))
        }
    }

    func rise(after entry: FoodEntry, today: Day) async throws -> Level? {
        guard entry.values.day == today else { return nil }
        return try await queue.read { database in
            let entries = try food.entries(on: today, db: database)
            let (detail, version) = try settings(on: today, db: database)
            let facts = detail.facts(on: today, kcals: entries.map(\.values.kcal), rule: version?.value)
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

    private func settings(on day: Day, db database: Database) throws -> (DayDetail, RuleVersion?) {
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

    static func version(on day: Day, db database: Database) throws -> RuleVersion? {
        // A NULL target on the latest rule disables the default; don't skip it.
        try Row.fetchOne(database, sql: """
            SELECT effective_date, target_kcal, threshold_delta_kcal FROM calorie_rules
            WHERE effective_date <= ? ORDER BY effective_date DESC LIMIT 1
            """, arguments: [day.iso]).map { row in
                RuleVersion(effectiveDate: try Day(row["effective_date"]), value: rule(row))
            }
    }

    static func rule(_ row: Row) -> CalorieRule {
        CalorieRule(target: row["target_kcal"], delta: row["threshold_delta_kcal"])
    }

    func apply(_ changes: [DayChange], on day: Day, today: Day) async throws {
        guard !changes.isEmpty else { return }
        try await queue.write { database in
            let stamp = now()
            var columns: [String] = []
            var values: [(any DatabaseValueConvertible)?] = [day.iso, stamp, stamp]
            var rule: CalorieRule?
            func set(_ column: String, _ value: (any DatabaseValueConvertible)?) {
                columns.append(column)
                values.append(value)
            }
            for change in changes {
                switch change {
                case .note(let text): set("note", text.flatMap(FoodDraft.nonBlank))
                case .workout(let text): set("workout_note", text.flatMap(FoodDraft.nonBlank))
                case .sleep(let value): set("sleep_quality", value)
                case .target(let value): set("target_override_kcal", value)
                case .mode(let mode): set("calorie_stats_mode", mode.rawValue)
                case .rule(let value): rule = value
                }
            }
            // Only column names chosen above are interpolated. Untouched fields stay untouched.
            if !columns.isEmpty {
                let names = columns.joined(separator: ",")
                let placeholders = values.map { _ in "?" }.joined(separator: ",")
                let updates = columns.map { "\($0)=excluded.\($0)" }.joined(separator: ",")
                try database.execute(sql: """
                    INSERT INTO daily_details(record_date,created_at,updated_at,\(names)) VALUES (\(placeholders))
                    ON CONFLICT(record_date) DO UPDATE SET updated_at=excluded.updated_at,\(updates)
                    """, arguments: StatementArguments(values))
            }
            if let rule {
                try database.execute(sql: """
                    INSERT INTO calorie_rules(effective_date,target_kcal,threshold_delta_kcal,created_at,updated_at)
                    VALUES (?,?,?,?,?) ON CONFLICT(effective_date) DO UPDATE SET target_kcal=excluded.target_kcal,
                        threshold_delta_kcal=excluded.threshold_delta_kcal, updated_at=excluded.updated_at
                    """, arguments: [today.iso, rule.target, rule.delta, stamp, stamp])
            }
        }
    }
}
