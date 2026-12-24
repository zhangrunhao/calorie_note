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
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct PresentedWeek: Identifiable { let id: Day }
    @State private var calendar: PresentedWeek?
    @State private var selection: Day?

    private var yearly: Bool { model.scope == .year }

    private var wide: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: 0) {
            StatisticsHeader(title: "热量统计", back: "首页") {
                if wide { scopes.frame(width: 230) } else { Color.clear.frame(width: 48, height: 1) }
            }
            if !wide { scopes.padding(.top, 14) }
            if let result = model.result {
                navigation(result)
                if let selected = model.selectedWeek {
                    CalorieChartView(result: result, today: model.session.today,
                                     selection: yearly ? selected.id : nil, select: selectWeek, move: model.move)
                    if yearly || !wide { summary(selected) }
                }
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
        .task(id: model.query) {
            if model.result == nil { await model.reload() }
        }
        .sheet(item: $calendar, onDismiss: finishSelection) { week in
            CalorieCalendarView(weekOf: week.id) { selection = $0 }
                .presentationDragIndicator(.visible)
                .presentationBackground(LedgerInk.paper)
        }
    }

    private func selectWeek(_ monday: Day) {
        if yearly {
            model.selectWeek(monday)
        } else {
            calendar = PresentedWeek(id: monday)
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
            scopeButton(.year, title: "最近一年")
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
        .accessibilityIdentifier(scope == .recent ? "stats.recent" : "stats.year")
    }

    private func navigation(_ result: WeeklyResult) -> some View {
        HStack(spacing: 2) {
            arrow(-1, id: "previous", title: yearly ? "前一页" : "前一周", symbol: "chevron.left")
            Text(result.range.dateLabel).font(.subheadline.bold()).accessibilityIdentifier("stats.range")
                .lineLimit(wide ? 1 : 2).minimumScaleFactor(0.65).monospacedDigit()
                .multilineTextAlignment(.center).frame(maxWidth: wide ? 320 : .infinity)
            arrow(1, id: "next", title: yearly ? "后一页" : "后一周", symbol: "chevron.right")
        }.padding(.vertical, wide ? 0 : 6)
    }

    private func arrow(_ weeks: Int, id: String, title: String, symbol: String) -> some View {
        let enabled = model.canMove(weeks)
        return Button { model.move(weeks) } label: {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .foregroundStyle(LedgerInk.blue.opacity(enabled ? 1 : 0.32)).disabled(!enabled)
        .accessibilityIdentifier("stats.\(id)").accessibilityLabel(title)
    }

    private func summary(_ row: WeeklyRow) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 26)) : AnyLayout(VStackLayout(spacing: 12))
        let date = row.id.year == row.range.upperBound.year ? "\(row.id.year)/\(row.shortRange)" : row.range.dateLabel
        let stacked = typeSize.isAccessibilitySize && !wide
        let heading = stacked ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
        return Button { calendar = PresentedWeek(id: row.id) } label: {
            layout {
                heading {
                    Text(date).lineLimit(2).monospacedDigit()
                    if !wide && !stacked { Spacer(minLength: 0) }
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                        Text("周月历")
                        Image(systemName: "chevron.right")
                    }.foregroundStyle(LedgerInk.blue)
                }.font(.subheadline.bold())
                HStack(spacing: 14) {
                    metric("日均热量 · \(row.calorieDays) 天", value: row.calorieLabel, unit: "kcal", color: LedgerInk.blue)
                    LedgerInk.line.frame(width: 1, height: wide ? 36 : 46)
                    metric("平均体重 · \(row.weightDays) 天", value: row.weightLabel, unit: "kg", color: LedgerInk.amber)
                }
            }.lineLimit(1).minimumScaleFactor(0.6).padding(.vertical, wide ? 6 : 16).contentShape(Rectangle())
        }
        .buttonStyle(.plain).overlay(alignment: .top) { LedgerInk.line.frame(height: 1) }
        .accessibilityLabel(row.spokenLabel).accessibilityHint("查看周月历").accessibilityIdentifier("stats.summary")
    }

    private func metric(_ title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(wide ? .title3.bold() : .title.bold()).foregroundStyle(color)
                Text(unit).font(.caption.bold()).foregroundStyle(color)
            }
        }.foregroundStyle(LedgerInk.muted).frame(maxWidth: .infinity, alignment: .leading)
    }
}
