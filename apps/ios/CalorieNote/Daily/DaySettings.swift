import Foundation

struct CalorieRule: Equatable, Sendable {
    let target: Int64?
    let delta: Int64
}

struct GoalEditor: Identifiable {
    let id = UUID()
    let target: Int64?

    init(snapshot: DaySnapshot, today: Day) {
        target = Self.activeTarget(in: snapshot, today: today)
    }

    static func activeTarget(in snapshot: DaySnapshot, today: Day) -> Int64? {
        // A legacy target may only exist on a future day. It must still be possible to cancel it.
        snapshot.todayTarget ?? (snapshot.summary.day > today ? snapshot.summary.target : nil)
    }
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
    case note(String?), sleep(Int?), mode(StatsMode)
}

enum GoalChange: Sendable {
    struct Invalid: Error {}
    case save(Int64), cancel

    static func validTarget(_ text: String) -> Int64? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int64(raw), value > 0 else { return nil }
        return value
    }
}
