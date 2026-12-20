import SwiftUI

extension Day {
    func relativeTitle(today: Day) -> String {
        if self == today { return "今天" }
        if self == (try? today.adding(days: -1)) { return "昨天" }
        if self == (try? today.adding(days: 1)) { return "明天" }
        return "每日记录"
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
        HStack(spacing: 4) {
            Button { showingCalendar = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").foregroundStyle(LedgerInk.blue)
                    Text(selection.label(today: today))
                        .foregroundStyle(selection == today ? LedgerInk.navy : LedgerInk.amber)
                    Image(systemName: "chevron.down").font(.caption).foregroundStyle(LedgerInk.blue)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("\(context).date")
            .accessibilityLabel("热量月历")
            .accessibilityValue(selection.iso)
            Spacer(minLength: 0)
            arrow(-1, icon: "chevron.left", label: "前一天", suffix: "previous")
            arrow(1, icon: "chevron.right", label: "后一天", suffix: "next")
        }
        .padding(.trailing, -10)
        .sheet(isPresented: $showingCalendar) { CalorieCalendarView(selection: $selection) }
    }

    private func arrow(_ offset: Int, icon: String, label: String, suffix: String) -> some View {
        let destination = try? selection.adding(days: offset)
        return Button {
            if let destination { selection = destination }
        } label: {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(LedgerInk.blue)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(destination == nil)
        .accessibilityLabel(label)
        .accessibilityIdentifier("\(context).\(suffix)")
    }
}
