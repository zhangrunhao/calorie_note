import SwiftUI

extension Period {
    var title: String {
        switch self {
        case .day: "日"
        case .week: "周"
        case .month: "月"
        }
    }
}

extension ClosedRange where Bound == Day {
    var dateLabel: String {
        let start = lowerBound
        let end = upperBound
        if start.year != end.year { return "\(start.iso) 至 \(end.iso)" }
        return "\(start.year)年\(start.month)月\(start.day)日 — \(end.month)月\(end.day)日"
    }
}

extension PeriodRow {
    var amount: String { value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—" }

    func title(for period: Period) -> String {
        let end = range.upperBound
        switch period {
        case .day: return id.label(today: id)
        case .week: return "\(id.month)/\(id.day) – \(end.month)/\(end.day)"
        case .month: return "\(id.year)年\(id.month)月"
        }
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
    @State private var detail: Day?
    @State private var position: Day?

    var body: some View {
        VStack(spacing: 0) {
            StatisticsHeader(title: "热量统计", back: "首页") {
                Button { model.showsChart.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: model.showsChart ? "tablecells" : "chart.xyaxis.line")
                        Text(model.showsChart ? "表格" : "折线图")
                    }.frame(minHeight: 44)
                }.accessibilityIdentifier("stats.toggle")
            }
            Picker("统计维度", selection: Binding(get: { model.period }, set: model.changePeriod)) {
                ForEach(Period.allCases, id: \.self) { period in Text(period.title).tag(period) }
            }
            .pickerStyle(.segmented).padding(.top, 14)
            pageBar
            StatisticsContent(model: model) {
                if model.showsChart {
                    chart
                } else {
                    table
                }
            }
        }
        .padding(.horizontal, 22).foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $detail) { day in PeriodDetailView(model: model, id: day) }
    }

    private var pageBar: some View {
        HStack(spacing: 2) {
            pageArrow(1, id: "previous", title: "上一页", symbol: "chevron.left")
            VStack(spacing: 0) {
                Text(model.range.dateLabel).font(.subheadline.weight(.semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                if !model.isRecent {
                    Button("回到最近", action: model.recent).font(.footnote.bold())
                        .foregroundStyle(LedgerInk.blue).accessibilityIdentifier("stats.recent")
                }
            }.frame(maxWidth: .infinity)
            pageArrow(-1, id: "next", title: "下一页", symbol: "chevron.right")
        }.padding(.horizontal, -10).padding(.vertical, 6)
    }

    private func pageArrow(_ offset: Int, id: String, title: String, symbol: String) -> some View {
        Button { model.move(offset) } label: {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .foregroundStyle(LedgerInk.blue).disabled(!model.canMove(offset))
        .accessibilityIdentifier("stats.\(id)").accessibilityLabel(title)
    }

    @ViewBuilder private var chart: some View {
        if model.rows.contains(where: { $0.value != nil }) {
            ScrollView {
                CalorieChartView(model: model)
                LedgerInk.navy.frame(height: 1)
                if let row = model.selected {
                    PeriodSummaryView(row: row, model: model)
                }
            }
            if let selected = model.selected {
                Button("查看明细") { open(selected) }.buttonStyle(LedgerAction())
                    .accessibilityIdentifier("stats.detail").padding(.vertical, 12)
            }
        } else {
            ContentUnavailableView {
                Label("这段时间没有可绘制的热量", systemImage: "chart.xyaxis.line")
            } actions: {
                Button("查看表格") { model.showsChart = false }.foregroundStyle(LedgerInk.blue)
            }
        }
    }

    @ViewBuilder private var table: some View {
        if model.period == .day {
            DailyStatisticsList(model: model, days: model.rows.flatMap(\.days))
        } else {
            HStack {
                Text(model.period == .month ? "月份" : "自然周").frame(maxWidth: .infinity, alignment: .leading)
                Text("日均 (kcal)")
                Text("计入天数").frame(width: 96, alignment: .trailing)
            }.font(.footnote).foregroundStyle(LedgerInk.muted).padding(.vertical, 10)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.rows.reversed()) { row in summaryButton(row) }
                }.scrollTargetLayout()
            }
            .scrollPosition(id: $position)
            .onAppear { if position == nil { position = model.selected?.id } }
        }
    }

    private func summaryButton(_ row: PeriodRow) -> some View {
        let title = row.title(for: model.period)
        return Button { open(row) } label: {
            HStack {
                Text(title).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                Text(row.amount).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                HStack {
                    Text("\(row.count) 天")
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(LedgerInk.blue)
                }.frame(width: 96, alignment: .trailing)
            }
            .font(.subheadline).frame(minHeight: 58).contentShape(Rectangle())
            .background(model.selected?.id == row.id ? LedgerInk.blue.opacity(0.08) : .clear)
            .overlay(alignment: .top) { LedgerInk.line.frame(height: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，日均 \(row.amount) kcal，计入 \(row.count) 天")
        .accessibilityIdentifier("stats.row.\(row.id.iso)")
    }

    private func open(_ row: PeriodRow) {
        model.select(row.id)
        detail = row.id
    }
}

struct StatisticsContent<Content: View>: View {
    let model: StatisticsModel
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            if model.readFailed {
                ContentUnavailableView {
                    Label("统计读取失败", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("重新加载") { Task { await model.reload() } }
                }
            } else if model.rows.isEmpty {
                ProgressView("正在加载统计").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content()
            }
        }
        .task(id: model.query) { await model.reload() }
        .alert("保存失败", isPresented: Binding(get: { model.writeError != nil }, set: { _ in model.writeError = nil })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(model.writeError ?? "") }
    }
}
