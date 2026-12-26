import Foundation

struct DayFacts: Sendable {
    let day: Day
    let kcals: [Int64?]
    let target: Int64?
    let delta: Int64?
    let mode: StatsMode
}

enum Level: Sendable {
    case green, yellow, red

    var title: String {
        switch self {
        case .green: "减脂范围"
        case .yellow: "平稳体重"
        case .red: "热量超标"
        }
    }
}

struct DaySummary: Equatable, Sendable {
    let day: Day
    let target: Int64?
    let mode: StatsMode
    /// Nil only when no food was recorded. Missing kcal contributes zero.
    let known: Decimal?
    /// Count of original blank kcal fields, not a grading or inclusion criterion.
    let unknown: Int
    let balance: Decimal?
    let level: Level?
    let included: Bool
    let delta: Int64?
}
