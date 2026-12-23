import SwiftUI

extension Day {
    func relativeTitle(today: Day) -> String? {
        if self == today { return "今天" }
        if self == (try? today.adding(days: -1)) { return "昨天" }
        if self == (try? today.adding(days: -2)) { return "前天" }
        if self == (try? today.adding(days: 1)) { return "明天" }
        return nil
    }

    var weekdayLabel: String { "周" + ["一", "二", "三", "四", "五", "六", "日"][mondayIndex] }

    func label(today: Day) -> String {
        let prefix = today.year == year ? "" : "\(year)年"
        return "\(prefix)\(month)月\(day)日 \(weekdayLabel)"
    }
}

struct DayBar: View {
    @Binding var selection: Day
    let today: Day
    var context = "day"
    @State private var showingCalendar = false

    var body: some View {
        let date = selection.label(today: today)
        let relative = selection.relativeTitle(today: today)
        Button { showingCalendar = true } label: {
            HStack(spacing: 8) {
                if context == "day" {
                    if let relative { Text(relative).font(LedgerInk.display) }
                } else {
                    Text("当前日期").font(.subheadline.bold())
                    Spacer(minLength: 0)
                }
                Text(date)
                    .font(context == "day" && relative == nil ? .title2.bold() : .subheadline.weight(.semibold))
                    .foregroundStyle(selection == today ? LedgerInk.navy : LedgerInk.amber)
                Image(systemName: context == "day" ? "chevron.down" : "chevron.right")
                    .font(.caption.bold()).foregroundStyle(LedgerInk.blue)
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(context).date")
        .accessibilityLabel([context == "day" ? relative : "当前日期", date, "热量月历"]
            .compactMap { $0 }.joined(separator: "，"))
        .accessibilityValue(selection.iso)
        .sheet(isPresented: $showingCalendar) { CalorieCalendarView(selection: $selection) }
    }
}
