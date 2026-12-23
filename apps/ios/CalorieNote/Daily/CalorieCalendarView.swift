import SwiftUI

struct CalorieCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @State private var browsing: Day?
    private let selection: Binding<Day>?
    private let week: Day?
    private let onSelect: (Day) -> Void

    init(selection: Binding<Day>) {
        self.selection = selection
        week = nil
        onSelect = { selection.wrappedValue = $0 }
    }

    init(weekOf week: Day, onSelect: @escaping (Day) -> Void) {
        selection = nil
        self.week = week
        self.onSelect = onSelect
    }

    private var month: Day { browsing ?? (week ?? selection?.wrappedValue ?? session.today).monthStart }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("热量月历").font(.custom("STSongti-SC-Bold", size: 26, relativeTo: .title2))
                Spacer()
                Button("回到今天") { select(session.today) }
                    .font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
                    .accessibilityIdentifier("calendar.today")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel("取消").accessibilityIdentifier("calendar.cancel")
            }
            LedgerInk.navy.frame(height: 2)
            ScrollView {
                if let week {
                    SelectedWeek(monday: week).id(session.revision)
                }
                HStack {
                    monthButton(-1, title: "上个月", icon: "chevron.left", id: "month.previous")
                    Spacer()
                    Text("\(String(month.year))年\(month.month)月").font(.title3.bold())
                    Spacer()
                    monthButton(1, title: "下个月", icon: "chevron.right", id: "month.next")
                }
                MonthContent(month: month, selection: selection?.wrappedValue, highlightedWeek: week,
                             today: session.today, select: select)
                    .id(month).id(week).id(session.today).id(session.revision)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 18)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
    }

    private func select(_ day: Day) {
        onSelect(day)
        dismiss()
    }

    private func monthButton(_ offset: Int, title: String, icon: String, id: String) -> some View {
        let next = try? month.adjacentMonth(offset)
        return Button { browsing = next } label: {
            Image(systemName: icon).frame(width: 44, height: 44)
        }
        .disabled(next == nil)
        .accessibilityLabel(title).accessibilityIdentifier(id)
    }
}

private struct SelectedWeek: View {
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    let monday: Day
    @State private var refreshed: WeeklyRow?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        if let row = store.statistics.visible.first(where: { $0.id == monday }) ?? refreshed {
            WeekSummary(week: row)
        } else {
            VStack {
                if failed {
                    Button("周摘要读取失败，重新加载") { attempt += 1 }.buttonStyle(.bordered)
                } else {
                    ProgressView("正在加载周摘要")
                }
            }
            .task(id: attempt) {
                failed = false
                do {
                    let row = try await store.days.weekSummary(starting: monday, today: session.today)
                    if !Task.isCancelled { refreshed = row }
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
        }
    }
}

private struct WeekSummary: View {
    let week: WeeklyRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(date(week.range.lowerBound)) — \(date(week.range.upperBound))").font(.headline)
            Divider()
            HStack {
                metric("日均热量", week.calorieLabel, unit: "kcal", ink: LedgerInk.blue, id: "stats.mean")
                metric("平均体重", week.weightLabel, unit: "kg", ink: LedgerInk.amber, id: "stats.weight")
            }
            Divider()
        }
    }

    private func date(_ day: Day) -> String {
        let year = week.range.lowerBound.year == week.range.upperBound.year ? "" : "\(day.year)年"
        return "\(year)\(day.month)月\(day.day)日"
    }

    private func metric(_ title: String, _ value: String, unit: String, ink: Color, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(LedgerInk.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title2.bold()).monospacedDigit().foregroundStyle(ink)
                    .accessibilityIdentifier(id)
                Text(unit).font(.footnote.bold())
            }.lineLimit(1).minimumScaleFactor(0.5)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Each month/today/revision has its own view identity, so late reads cannot replace newer results.
private struct MonthContent: View {
    @Environment(LedgerStore.self) private var store
    let month: Day
    let selection: Day?
    let highlightedWeek: Day?
    let today: Day
    let select: (Day) -> Void
    @State private var grid: CalendarGrid?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 6) {
            if let grid {
                HStack(spacing: 3) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in
                        Text(label).font(.subheadline).foregroundStyle(LedgerInk.muted).frame(maxWidth: .infinity)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(grid.rows) { row in weekRow(row) }
                }
                HStack(spacing: 9) {
                    Text("✓ 达标").foregroundStyle(Level.green.ink)
                    Text("↑ 轻微偏航").foregroundStyle(Level.yellow.ink)
                    Text("! 特殊场景").foregroundStyle(Level.red.ink)
                    Label("有备注", systemImage: "note.text")
                }.font(.caption2.bold()).padding(.vertical, 8)
                if highlightedWeek == nil { totals(grid) }
                Text("* 有未填热量，数字仅含已填部分").font(.footnote).foregroundStyle(LedgerInk.muted)
            } else if failed {
                VStack(spacing: 12) {
                    Text("月历读取失败。")
                    Button("重新加载") { attempt += 1 }.buttonStyle(.bordered)
                }
            } else {
                ProgressView("正在加载月历")
            }
        }
        .task(id: attempt) {
            failed = false
            do {
                let result = try await store.days.summaries(in: CalendarGrid.range(for: month), today: today)
                guard !Task.isCancelled else { return }
                grid = CalendarGrid(days: result, month: month, highlightedWeek: highlightedWeek)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func weekRow(_ row: CalendarGrid.Row) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return HStack(spacing: 3) {
            ForEach(0..<row.id.mondayIndex, id: \.self) { _ in Color.clear }
            ForEach(row.days) { item in
                CalendarCell(item: item, selected: item.id == selection,
                             inWeek: row.highlighted, today: item.id == today) {
                    select(item.id)
                }
                .opacity(item.id.monthStart == month || row.highlighted ? 1 : 0.7)
            }
            ForEach((row.id.mondayIndex + row.days.count)..<7, id: \.self) { _ in Color.clear }
        }
        .padding(3)
        .background(LedgerInk.blue.opacity(row.highlighted ? 0.08 : 0), in: shape)
        .overlay { if row.highlighted { shape.strokeBorder(LedgerInk.blue, lineWidth: 2).allowsHitTesting(false) } }
    }

    private func totals(_ grid: CalendarGrid) -> some View {
        let average = grid.average
        return VStack(alignment: .leading, spacing: 7) {
            LedgerInk.navy.frame(height: 2)
            Text("本月日均摄入").font(.subheadline).foregroundStyle(LedgerInk.muted)
            HStack(alignment: .firstTextBaseline) {
                Text(average.value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—")
                    .font(.title.bold()).monospacedDigit().minimumScaleFactor(0.5)
                    .foregroundStyle(LedgerInk.blue).accessibilityIdentifier("month.mean")
                Text("kcal").font(.footnote.bold())
                Spacer()
                Text("计入 \(average.count) 天").font(.subheadline.bold()).accessibilityIdentifier("month.count")
            }
        }
    }
}

private struct CalendarCell: View {
    let item: CalendarDay
    let selected: Bool
    let inWeek: Bool
    let today: Bool
    let action: () -> Void

    var body: some View {
        let day = item.summary
        let ink = day.level?.ink ?? LedgerInk.navy
        let amount = day.known.map { String(describing: $0) } ?? "—"
        let missing = day.unknown > 0
        let shape = RoundedRectangle(cornerRadius: 5)
        return Button(action: action) {
            VStack(spacing: 5) {
                Text(String(item.id.day)).font(.subheadline.bold()).underline(today)
                Text(amount + (missing ? "*" : "")).font(.caption2.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(ink)
            .background(ink.opacity(day.level == nil ? 0 : 0.12), in: shape)
            .overlay { if selected { shape.strokeBorder(LedgerInk.blue, lineWidth: 2) } }
            .overlay(alignment: .topLeading) {
                if day.level == .yellow || day.level == .red {
                    Text(day.level == .red ? "!" : "↑").foregroundStyle(ink).font(.caption2.bold()).padding(2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if item.hasNote { Image(systemName: "note.text").font(.system(size: 9)).padding(3) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calendar.\(item.id.iso)")
        .accessibilityLabel([item.id.iso, today ? "今天" : nil, inWeek ? "所选周" : nil,
                             day.known == nil ? "无已知热量" : "\(amount) kcal", day.level?.title,
                             missing ? "有未填热量" : nil, item.hasNote ? "有备注" : nil]
            .compactMap { $0 }.joined(separator: "，"))
        .accessibilityAddTraits(selected || inWeek ? .isSelected : [])
    }
}
