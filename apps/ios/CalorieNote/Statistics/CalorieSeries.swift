import Foundation

struct PeriodRow: Identifiable, Sendable {
    enum Point: Sendable { case solid, hollow, missing }

    let range: ClosedRange<Day>
    let days: [DaySummary]
    let value: Decimal?
    let count: Int
    let target: Int64?
    let point: Point
    let segment: Day?
    let targetSegment: Day?
    var id: Day { range.lowerBound }
}

enum CalorieSeries {
    /// Input is the ordered daily series including blank dates, not only days with food.
    static func rows(_ days: [DaySummary], by period: Period) throws -> [PeriodRow] {
        guard let first = days.first, let last = days.last else { return [] }
        let windows = try Periods.intersections(in: first.day...last.day, by: period)
        var remaining = days[...]
        var segment: Day?
        var targetSegment: Day?
        return windows.map { range in
            let slice = Array(remaining.prefix { $0.day <= range.upperBound })
            remaining = remaining.dropFirst(slice.count)
            let daily = period == .day ? slice.first : nil
            let average = CalorieEngine.average(slice)
            let value = daily?.known ?? average.value
            let point: PeriodRow.Point
            if value == nil {
                point = .missing
            } else {
                point = average.count == 0 ? .hollow : .solid
            }
            // Separate IDs keep Charts from bridging holes in either series.
            segment = point == .solid ? segment ?? range.lowerBound : nil
            targetSegment = daily?.target == nil ? nil : targetSegment ?? range.lowerBound
            return PeriodRow(range: range, days: slice, value: value, count: average.count, target: daily?.target,
                             point: point, segment: segment, targetSegment: targetSegment)
        }
    }
}
