import SwiftUI

extension ClosedRange where Bound == Day {
    var dateLabel: String {
        let start = lowerBound
        let end = upperBound
        if start.year != end.year { return "\(start.iso) 至 \(end.iso)" }
        return "\(start.year)年\(start.month)月\(start.day)日 — \(end.month)月\(end.day)日"
    }
}

struct StatisticsHeader<Trailing: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let back: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 4) { Image(systemName: "chevron.left"); Text(back) }
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("stats.back")
            Spacer(minLength: 4)
            Text(title).font(.custom("STSongti-SC-Bold", size: 28, relativeTo: .title))
                .foregroundStyle(LedgerInk.navy).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            trailing()
        }
        .font(.subheadline.bold()).foregroundStyle(LedgerInk.blue).padding(.vertical, 6)
        LedgerInk.navy.frame(height: 2)
    }
}

struct StatisticsView: View {
    let model: StatisticsModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var week: WeeklyRow?
    @State private var selection: Day?

    private var wide: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: 0) {
            StatisticsHeader(title: "热量统计", back: "首页") {
                if wide { scopes.frame(width: 230) } else { Color.clear.frame(width: 48, height: 1) }
            }
            if !wide { scopes.padding(.top, 14) }
            if let result = model.result {
                navigation(result)
                chart(result)
                if model.lastPosition > 0 { scrubber }
                if !wide, let last = model.visible.last { summary(last) }
            } else if model.readFailed {
                ContentUnavailableView {
                    Label("统计读取失败", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("重新加载") { Task { await model.reload() } }
                }
            } else {
                ProgressView("正在加载统计").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 22).foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: model.query) { await model.reload() }
        .sheet(item: $week, onDismiss: finishSelection) { row in
            CalorieCalendarView(weekOf: row.id) { selection = $0 }
                .presentationDragIndicator(.visible)
                .presentationBackground(LedgerInk.paper)
        }
    }

    private func finishSelection() {
        guard let day = selection else { return }
        selection = nil
        model.session.select(day)
        dismiss()
    }

    private var scopes: some View {
        HStack(spacing: 0) {
            scopeButton(.all, title: "全部")
            scopeButton(.recent, title: "最近 8 周")
        }
        .padding(3).background(LedgerInk.blue.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }

    private func scopeButton(_ scope: WeeklyScope, title: String) -> some View {
        let selected = model.scope == scope
        return Button { model.show(scope) } label: {
            Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(selected ? LedgerInk.blue : LedgerInk.navy)
                .frame(maxWidth: .infinity, minHeight: 36).contentShape(Rectangle())
                .background(selected ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(scope == .recent ? "stats.recent" : "stats.all")
    }

    private func navigation(_ result: WeeklyResult) -> some View {
        HStack(spacing: 2) {
            arrow(-1, id: "previous", title: "前一周", symbol: "chevron.left")
            VStack(spacing: 1) {
                Text(result.range.dateLabel).font(.subheadline.bold()).accessibilityIdentifier("stats.range")
                if model.lastPosition > 0, let first = model.visible.first, let last = model.visible.last {
                    Text((first.id...last.range.upperBound).dateLabel).font(.caption).foregroundStyle(LedgerInk.muted)
                        .accessibilityIdentifier("stats.visible")
                }
            }.lineLimit(1).minimumScaleFactor(0.65).monospacedDigit().frame(maxWidth: wide ? 320 : .infinity)
            arrow(1, id: "next", title: "后一周", symbol: "chevron.right")
        }.padding(.vertical, wide ? 0 : 6)
    }

    private func arrow(_ weeks: Int, id: String, title: String, symbol: String) -> some View {
        Button { model.move(weeks) } label: {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .foregroundStyle(LedgerInk.blue).disabled(!model.canMove(weeks))
        .accessibilityIdentifier("stats.\(id)").accessibilityLabel(title)
    }

    private var scrubber: some View {
        Slider(value: Binding(get: { Double(model.position) }, set: { model.seek(Int($0.rounded())) }),
               in: 0...Double(model.lastPosition), step: 1)
            .tint(LedgerInk.blue).accessibilityLabel("浏览全部周").accessibilityIdentifier("stats.history")
            .accessibilityValue(model.visible.first?.id.iso ?? "")
    }

    private func chart(_ result: WeeklyResult) -> some View {
        GeometryReader { geometry in
            Group {
                if result.hasSamples {
                    CalorieChartView(rows: model.visible, axes: result.axes, today: model.session.today) { week = $0 }
                } else {
                    Text("这段时间没有记录").foregroundStyle(LedgerInk.muted).accessibilityIdentifier("stats.empty")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 10).onEnded { drag in
                let distance = drag.translation.width
                guard abs(distance) > max(18, abs(drag.translation.height)) else { return }
                let fraction = min(1, abs(distance) / max(1, geometry.size.width))
                let weeks = max(1, Int((fraction * CGFloat(model.visible.count)).rounded()))
                model.move(distance > 0 ? -weeks : weeks)
            })
        }
    }

    private func summary(_ row: WeeklyRow) -> some View {
        Button { week = row } label: {
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "calendar").foregroundStyle(LedgerInk.blue)
                    Text(row.range.contains(model.session.today) ? "本周" : "所选周")
                    Text("\(row.id.month)/\(row.id.day) – \(row.range.upperBound.month)/\(row.range.upperBound.day)")
                    Spacer()
                    Text("计入 \(row.calorieDays) 天").foregroundStyle(LedgerInk.muted)
                    Image(systemName: "chevron.right").foregroundStyle(LedgerInk.blue)
                }.font(.subheadline.bold())
                HStack {
                    metric("日均热量", value: row.calorieLabel, unit: "kcal", color: LedgerInk.blue)
                    metric("平均体重", value: row.weightLabel, unit: "kg", color: LedgerInk.amber)
                }
            }.lineLimit(1).minimumScaleFactor(0.55).padding(.vertical, 16).contentShape(Rectangle())
        }
        .buttonStyle(.plain).overlay(alignment: .top) { LedgerInk.line.frame(height: 1) }
        .accessibilityLabel(row.spokenLabel).accessibilityIdentifier("stats.summary")
    }

    private func metric(_ title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title.bold()).foregroundStyle(color)
                Text(unit).font(.caption.bold())
            }
        }.foregroundStyle(LedgerInk.muted).frame(maxWidth: .infinity, alignment: .leading)
    }
}
