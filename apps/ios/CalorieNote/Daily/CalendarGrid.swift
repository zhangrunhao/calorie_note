import Foundation

struct CalendarGrid {
    struct Row: Identifiable {
        let id: Day
        let days: ArraySlice<CalendarDay>
        let highlighted: Bool
    }

    let rows: [Row]
    let average: (value: Decimal?, count: Int)

    static func range(for month: Day) throws -> ClosedRange<Day> {
        let bounds = try month.monthRange
        let first = bounds.lowerBound
        let last = bounds.upperBound
        // At the limits of Day (years 1 and 9999), leave unsupported slots empty.
        let monday = (try? first.adding(days: -first.mondayIndex)) ?? first
        let sunday = (try? last.adding(days: 6 - last.mondayIndex)) ?? last
        return monday...sunday
    }

    init(days: [CalendarDay], month: Day, highlightedWeek: Day?) {
        var rows: [Row] = []
        var remaining = days[...]
        while let first = remaining.first {
            let week = remaining.prefix(7 - first.id.mondayIndex)
            rows.append(Row(id: first.id, days: week, highlighted: first.id == highlightedWeek))
            remaining = remaining.dropFirst(week.count)
        }
        self.rows = rows
        average = CalorieEngine.average(days.filter { $0.id.monthStart == month.monthStart }.map(\.summary))
    }
}
