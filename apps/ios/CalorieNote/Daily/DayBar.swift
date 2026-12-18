import SwiftUI

extension Day {
    func relativeTitle(today: Day) -> String {
        if self == today { return "今天" }
        if self == (try? today.adding(days: -1)) { return "昨天" }
        if self == (try? today.adding(days: 1)) { return "明天" }
        return "每日记录"
    }

    func label(today: Day) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
        let weekday = date.map { calendar.component(.weekday, from: $0) } ?? 1
        let suffix = ["日", "一", "二", "三", "四", "五", "六"][weekday - 1]
        let prefix = today.year == year ? "" : "\(year)年"
        return "\(prefix)\(month)月\(day)日 周\(suffix)"
    }
}

struct DayBar: View {
    @Binding var selection: Day
    let today: Day
    var context = "day"

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .foregroundStyle(LedgerInk.blue)
                .accessibilityHidden(true)
            Text(selection.label(today: today))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selection == today ? LedgerInk.navy : LedgerInk.amber)
                .accessibilityIdentifier("\(context).date")
                .accessibilityValue(selection.iso)
            Spacer(minLength: 0)
            arrow(-1, icon: "chevron.left", label: "前一天", suffix: "previous")
            arrow(1, icon: "chevron.right", label: "后一天", suffix: "next")
        }
        .padding(.trailing, -10)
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
