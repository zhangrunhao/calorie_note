import Foundation

struct CalorieThresholds {
    let target: Int64
    let delta: Int64

    var redStart: Decimal { Decimal(target) + Decimal(delta) }

    func level(for total: Decimal) -> Level {
        if total <= Decimal(target) { return .green }
        return total < redStart ? .yellow : .red
    }
}

enum CalorieEngine {
    static func includes(_ mode: StatsMode, day: Day, today: Day, total: Decimal?) -> Bool {
        day < today && mode != .exclude && (total ?? 0) > 0
    }

    static func evaluate(_ facts: DayFacts, today: Day) -> DaySummary {
        var sum = Decimal.zero
        var missing = 0
        for kcal in facts.kcals {
            sum += Decimal(kcal ?? 0)
            if kcal == nil { missing += 1 }
        }
        let total = facts.kcals.isEmpty ? nil : sum
        let included = includes(facts.mode, day: facts.day, today: today, total: total)

        var balance: Decimal?
        var level: Level?
        if let total, let target = facts.target {
            balance = Decimal(target) - total
            if let delta = facts.delta {
                level = CalorieThresholds(target: target, delta: delta).level(for: total)
            }
        }
        return DaySummary(day: facts.day, target: facts.target, mode: facts.mode, known: total,
                          unknown: missing, balance: balance, level: level, included: included, delta: facts.delta)
    }

    static func rise(before: DaySummary, after: DaySummary, today: Day) -> Level? {
        guard before.day == today, after.day == today else { return nil }
        return switch (before.level, after.level) {
        case (.green, .yellow): .yellow
        case (.green, .red), (.yellow, .red): .red
        default: nil
        }
    }

    static func average(_ days: [DaySummary]) -> (value: Decimal?, count: Int) {
        let values = days.filter(\.included).compactMap(\.known)
        guard !values.isEmpty else { return (nil, 0) }
        return (values.reduce(.zero, +) / Decimal(values.count), values.count)
    }
}
