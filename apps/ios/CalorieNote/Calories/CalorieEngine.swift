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
        switch mode {
        case .auto: day != today && (total ?? 0) > 0
        case .include: total != nil
        case .exclude: false
        }
    }

    static func evaluate(_ facts: DayFacts, today: Day) -> DaySummary {
        let values = facts.kcals.compactMap { $0 }
        let missing = facts.kcals.count - values.count
        let total: Decimal? = values.isEmpty ? nil : values.reduce(.zero) { $0 + Decimal($1) }
        let included = includes(facts.mode, day: facts.day, today: today, total: total)

        var balance: Decimal?
        var level: Level?
        if let total, let target = facts.target {
            let difference = Decimal(target) - total
            if missing == 0 { balance = difference }
            // A partial day still has a grade. An override alone has no threshold.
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
