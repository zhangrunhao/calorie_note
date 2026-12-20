import Foundation

struct ReviewFile: Sendable {
    let filename: String
    let data: Data
    let dayCount: Int
    let weekCount: Int
    let monthCount: Int
    let foodCount: Int
    let weightCount: Int
    let average: Decimal?
    let includedDays: Int
}

struct ReviewExport: Sendable {
    let days: DayRepository

    func make(range: ClosedRange<Day>, today: Day) async throws -> ReviewFile {
        // Capture all source rows in one read transaction. Encoding never holds the database queue.
        let (calendar, food, weights) = try await days.queue.read { database in
            let calendar = try DayRepository.summaries(in: range, today: today, db: database)
            let food = try days.food.entries(in: range, db: database)
            let weights = try WeightRepository.entries(in: range, db: database)
            return (calendar, food, weights)
        }
        try Task.checkCancellation()
        let groupedFood = Dictionary(grouping: food, by: \.values.day)
        let groupedWeights = Dictionary(grouping: weights, by: \.day)
        let records = calendar.map { day in
            ReviewReport.daily(day, food: groupedFood[day.id] ?? [], weights: groupedWeights[day.id] ?? [])
        }
        let summaries = calendar.map(\.summary)
        let average = CalorieEngine.average(summaries)
        let report = try ReviewReport(from: range.lowerBound.iso, end: range.upperBound.iso, days: records,
                                      weeks: ReviewReport.aggregates(summaries, by: .week),
                                      months: ReviewReport.aggregates(summaries, by: .month))
        try Task.checkCancellation()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try ReviewFile(filename: "calorie-note-review_\(report.from)_\(report.end).json",
                              data: encoder.encode(report), dayCount: records.count, weekCount: report.weeks.count,
                              monthCount: report.months.count, foodCount: food.count, weightCount: weights.count,
                              average: average.value, includedDays: average.count)
    }
}
