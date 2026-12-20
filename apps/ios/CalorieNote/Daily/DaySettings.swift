import Foundation

struct CalorieRule: Equatable, Sendable {
    let target: Int64?
    let delta: Int64
}

struct RuleVersion: Sendable {
    let effectiveDate: Day
    let value: CalorieRule
}

struct DayDetail: Equatable, Sendable {
    static let sleepLabels = ["未记录", "极差", "差", "一般", "好", "极好"]

    var note: String?
    var sleep: Int?
    var workout: String?
    var target: Int64?
    var mode: StatsMode = .auto

    var hasNote: Bool { note?.contains { !$0.isWhitespace } == true }

    func facts(on day: Day, kcals: [Int64?], rule: CalorieRule?) -> DayFacts {
        DayFacts(day: day, kcals: kcals, target: target ?? rule?.target, delta: rule?.delta, mode: mode)
    }
}

enum DayChange: Sendable {
    case note(String?), sleep(Int?), workout(String?), target(Int64?), mode(StatsMode), rule(CalorieRule)
}

enum DaySettingsScope { case details, defaults }

struct DaySettingsDraft {
    enum Invalid: LocalizedError {
        case goal, delta

        var errorDescription: String? {
            switch self {
            case .goal: "热量目标请填正整数，或留空。"
            case .delta: "请填写正整数分级差值。"
            }
        }
    }

    let summary: DaySummary
    private let original: DayDetail
    private let version: RuleVersion?
    private let defaults: CalorieRule?
    var note: String
    var sleep: Int?
    var workout: String
    var target: String
    var mode: StatsMode
    var defaultTarget: String
    var delta: String

    init(_ snapshot: DaySnapshot) {
        summary = snapshot.summary
        original = snapshot.detail
        version = snapshot.version
        defaults = snapshot.defaults
        note = original.note ?? ""
        sleep = original.sleep
        workout = original.workout ?? ""
        target = original.target.map(String.init) ?? ""
        mode = original.mode
        defaultTarget = defaults?.target.map(String.init) ?? ""
        delta = defaults.map { String($0.delta) } ?? ""
    }

    func changes(for scope: DaySettingsScope) throws -> [DayChange] {
        if scope == .defaults {
            guard let rule = try proposedRule(), rule != defaults else { return [] }
            return [.rule(rule)]
        }
        var edits: [DayChange] = []
        if note != original.note ?? "" { edits.append(.note(note)) }
        if sleep != original.sleep { edits.append(.sleep(sleep)) }
        if workout != original.workout ?? "" { edits.append(.workout(workout)) }
        let single = try positive(target)
        if single != original.target { edits.append(.target(single)) }
        if mode != original.mode { edits.append(.mode(mode)) }
        return edits
    }

    func fallback(today: Day) -> CalorieRule? {
        // Today's edit cannot replace a historical rule or one already effective after today.
        if summary.day < today { return version?.value }
        if let version, version.effectiveDate > today { return version.value }
        return try? proposedRule()
    }

    func preview(today: Day) -> CalorieThresholds? {
        guard let rule = fallback(today: today) else { return nil }
        do {
            guard let value = try positive(target) ?? rule.target else { return nil }
            return CalorieThresholds(target: value, delta: rule.delta)
        } catch { return nil }
    }

    private func proposedRule() throws -> CalorieRule? {
        let goal = try positive(defaultTarget)
        if let value = try positive(delta, error: .delta) {
            return CalorieRule(target: goal, delta: value)
        }
        guard goal == nil else { throw Invalid.delta }
        return defaults.map { CalorieRule(target: nil, delta: $0.delta) }
    }

    private func positive(_ text: String, error: Invalid = .goal) throws -> Int64? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int64(raw), number > 0 else {
            throw error
        }
        return number
    }
}
