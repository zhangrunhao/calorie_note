import Foundation

// Synthesized Encodable normally drops nil optionals. The review format distinguishes null from a missing key.
@propertyWrapper
struct ExplicitNull<Value: Encodable & Sendable>: Encodable, Sendable {
    let wrappedValue: Value?

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if let wrappedValue {
            try container.encode(wrappedValue)
        } else {
            try container.encodeNil()
        }
    }
}

/// An analysis file, deliberately independent of storage rows, preferences and the backup format.
struct ReviewReport: Encodable, Sendable {
    let type = "calorie-note.review"
    let version = 2
    let from: String
    let end: String
    let days: [Daily]
    let weeks: [ReviewAggregate]
    let months: [ReviewAggregate]

    private enum CodingKeys: String, CodingKey {
        case type, version, from, days, weeks, months
        case end = "to"
    }

    struct Entry: Encodable, Sendable {
        @ExplicitNull var name: String?
        @ExplicitNull var portion: String?
        @ExplicitNull var kcal: Int64?
        @ExplicitNull var category: String?
        @ExplicitNull var note: String?
    }

    struct Weight: Encodable, Sendable {
        @ExplicitNull var tag: String?
        let weightKg: Decimal
    }

    struct Daily: Encodable, Sendable {
        let date: String
        let entries: [Entry]
        let weights: [Weight]
        @ExplicitNull var sleepQuality: String?
        @ExplicitNull var workoutNote: String?
        @ExplicitNull var note: String?
        @ExplicitNull var totalKcal: Decimal?
        let unknownCount: Int
        @ExplicitNull var targetKcal: Int64?
        @ExplicitNull var thresholdDeltaKcal: Int64?
        @ExplicitNull var grade: String?
        let mode: String
        let included: Bool
    }

    static func daily(_ item: CalendarDay, food: [FoodEntry], weights: [WeightEntry]) -> Daily {
        let summary = item.summary
        let entries = food.map { entry in
            let value = entry.values
            return Entry(name: value.name, portion: value.portion, kcal: value.kcal,
                         category: value.category?.title, note: value.note)
        }
        let measurements = weights.map { Weight(tag: $0.tag?.rawValue, weightKg: Decimal($0.grams) / 1000) }
        return Daily(date: item.id.iso, entries: entries, weights: measurements,
                     sleepQuality: item.detail.sleep.map { DayDetail.sleepLabels[$0] },
                     workoutNote: item.detail.workout, note: item.detail.note,
                     totalKcal: summary.known, unknownCount: summary.unknown, targetKcal: summary.target,
                     thresholdDeltaKcal: summary.delta, grade: summary.level?.title,
                     mode: summary.mode.rawValue, included: summary.included)
    }

    static func aggregates(_ summaries: [DaySummary], by period: Period) throws -> [ReviewAggregate] {
        try CalorieSeries.rows(summaries, by: period).map { row in
            ReviewAggregate(from: row.range.lowerBound.iso, end: row.range.upperBound.iso,
                            includedDays: row.count, averageKcal: row.value)
        }
    }
}

struct ReviewAggregate: Encodable, Sendable {
    let from: String
    let end: String
    let includedDays: Int
    @ExplicitNull var averageKcal: Decimal?

    private enum CodingKeys: String, CodingKey {
        case from, includedDays, averageKcal
        case end = "to"
    }
}
