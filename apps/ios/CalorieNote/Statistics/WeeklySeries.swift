import Foundation

struct WeeklyRow: Identifiable, Sendable {
    let range: ClosedRange<Day>
    let calories: Decimal?
    let weight: Decimal?
    let calorieDays: Int
    let weightDays: Int
    let weightSegment: Day?

    var id: Day { range.lowerBound }
    var hasSample: Bool { calories != nil || weight != nil }
}

enum WeeklySeries {
    static func rows(in range: ClosedRange<Day>, days: [DaySummary], weights: [WeightEntry],
                     previousSegment: Day? = nil) throws -> [WeeklyRow] {
        let summaries = try Dictionary(grouping: days) { try Periods.monday($0.day) }
        let entries = try Dictionary(grouping: weights) { try Periods.monday($0.day) }
        var segment = previousSegment
        var result: [WeeklyRow] = []
        var monday = range.lowerBound
        while monday <= range.upperBound {
            let sunday = try monday.adding(days: 6)
            let average = CalorieEngine.average(summaries[monday] ?? [])
            let samples = entries[monday] ?? []
            let grams = samples.reduce(Decimal.zero) { $0 + Decimal($1.grams) }
            let weight = samples.isEmpty ? nil : grams / Decimal(samples.count) / 1000
            segment = weight == nil ? nil : segment ?? monday
            result.append(WeeklyRow(range: monday...sunday, calories: average.value, weight: weight,
                                    calorieDays: average.count, weightDays: samples.count, weightSegment: segment))
            if sunday == range.upperBound { break }
            monday = try sunday.adding(days: 1)
        }
        return result
    }
}

struct WeeklyAxes: Sendable {
    let calories: ClosedRange<Decimal>
    let weight: ClosedRange<Decimal>

    init(rows: [WeeklyRow]) {
        let maximum = rows.compactMap(\.calories).max() ?? 0
        calories = 0...max(1000, Self.roundUp(maximum / 900) * 1000)
        let weights = rows.compactMap(\.weight)
        let low = weights.min() ?? 0
        let high = weights.max() ?? 1
        let span = max(2, Self.roundUp((high - low + 1) / 2) * 2)
        let bottom = max(0, Self.roundUp(low + high - span) / 2)
        weight = bottom...(bottom + span)
    }

    private static func roundUp(_ value: Decimal) -> Decimal {
        var input = value
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 0, .up)
        return rounded
    }
}
