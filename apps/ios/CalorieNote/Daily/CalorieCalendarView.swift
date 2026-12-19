import SwiftUI

struct CalorieCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @Binding var selection: Day
    @State private var browsing: Day?

    private var month: Day { browsing ?? selection.monthStart }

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
            HStack {
                monthButton(-1, title: "上个月", icon: "chevron.left", id: "month.previous")
                Spacer()
                Text("\(String(month.year))年\(month.month)月").font(.title3.bold())
                Spacer()
                monthButton(1, title: "下个月", icon: "chevron.right", id: "month.next")
            }
            MonthContent(month: month, selection: selection, today: session.today, select: select)
                .id(month).id(session.revision)
        }
        .padding(.horizontal, 14).padding(.vertical, 18)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
    }

    private func select(_ day: Day) {
        selection = day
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

// Each month/revision has its own view identity, so a late read cannot replace a newer month.
private struct MonthContent: View {
    @Environment(LedgerStore.self) private var store
    let month: Day
    let selection: Day
    let today: Day
    let select: (Day) -> Void
    @State private var items: [CalendarDay]?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let items {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 3), count: 7),
                              spacing: 6) {
                        ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in
                            Text(label).font(.subheadline).foregroundStyle(LedgerInk.muted).padding(.bottom, 6)
                        }
                        ForEach(0..<month.mondayIndex, id: \.self) { _ in Color.clear }
                        ForEach(items) { item in
                            CalendarCell(item: item, selected: item.id == selection, today: item.id == today) {
                                select(item.id)
                            }
                        }
                    }
                    Divider().padding(.vertical, 10)
                    HStack(spacing: 9) {
                        Text("✓ 达标").foregroundStyle(Level.green.ink)
                        Text("↑ 轻微偏航").foregroundStyle(Level.yellow.ink)
                        Text("! 特殊场景").foregroundStyle(Level.red.ink)
                        Label("有备注", systemImage: "note.text")
                    }.font(.caption2.bold())
                }
                totals(items)
            } else if failed {
                VStack(spacing: 12) {
                    Text("月历读取失败。")
                    Button("重新加载") { attempt += 1 }.buttonStyle(.bordered)
                }.frame(maxHeight: .infinity)
            } else {
                ProgressView("正在加载月历").frame(maxHeight: .infinity)
            }
        }
        .task(id: attempt) {
            failed = false
            do {
                let result = try await store.days.summaries(in: month.monthRange, today: today)
                if !Task.isCancelled { items = result }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func totals(_ items: [CalendarDay]) -> some View {
        let average = CalorieEngine.average(items.map(\.summary))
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
            Text("* 有未填热量，数字仅含已填部分").font(.footnote).foregroundStyle(LedgerInk.muted)
        }
    }
}

private struct CalendarCell: View {
    let item: CalendarDay
    let selected: Bool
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
            .frame(maxWidth: .infinity, minHeight: 55)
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
        .accessibilityLabel([item.id.iso, today ? "今天" : nil, day.known == nil ? "无已知热量" : "\(amount) kcal",
                             day.level?.title, missing ? "有未填热量" : nil, item.hasNote ? "有备注" : nil]
            .compactMap { $0 }.joined(separator: "，"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
