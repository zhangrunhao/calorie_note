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
}

struct DaySummary: Equatable, Sendable {
    let day: Day
    let target: Int64?
    let mode: StatsMode
    let known: Decimal?
    let unknown: Int
    let balance: Decimal?
    let level: Level?
    let included: Bool
}
