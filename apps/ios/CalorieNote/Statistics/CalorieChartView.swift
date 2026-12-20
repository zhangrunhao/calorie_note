import Charts
import SwiftUI

struct CalorieChartView: View {
    let model: StatisticsModel
    private let targetColor = Color(red: 0.56, green: 0.40, blue: 0.18)

    var body: some View {
        let rows = model.rows
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.period == .day ? "每日摄入" : "日均摄入").font(.headline)
                Text("(kcal)")
                Spacer()
                Text([Period.day: "7 天", .week: "8 个自然周", .month: "12 个自然月"][model.period] ?? "")
            }.font(.caption)
            Chart {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    marks(row, at: index)
                }
            }
            .chartXScale(domain: -0.5...(Double(rows.count) - 0.5))
            .chartYScale(domain: bounds(rows))
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) {
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(LedgerInk.line)
                    AxisValueLabel().foregroundStyle(LedgerInk.muted)
                }
            }
            .chartXAxis {
                AxisMarks(values: rows.indices.map { Double($0) }) { axis in
                    if let value = axis.as(Double.self), rows.indices.contains(Int(value)) {
                        AxisValueLabel(centered: false, anchor: .top, collisionResolution: .disabled) {
                            let row = rows[Int(value)]
                            Text(label(row.id)).font(.caption2)
                                .foregroundStyle(row.id == model.selected?.id ? LedgerInk.blue : LedgerInk.muted)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plot = proxy.plotFrame {
                        let rect = geometry[plot]
                        HStack(spacing: 0) {
                            ForEach(rows) { row in
                                Button { model.select(row.id) } label: {
                                    Color.clear.contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(row.title(for: model.period))，\(row.amount) kcal")
                                .accessibilityIdentifier("stats.point.\(row.id.iso)")
                            }
                        }
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                    }
                }
            }
            .frame(height: 260)
            if model.period == .day {
                HStack(spacing: 14) {
                    Label("计入", systemImage: "circle.fill").foregroundStyle(LedgerInk.blue)
                    Label("未计入", systemImage: "circle").foregroundStyle(LedgerInk.muted)
                    Label("当日目标", systemImage: "line.diagonal").foregroundStyle(targetColor)
                }.font(.caption)
            }
        }.padding(.vertical, 14)
    }

    // Only drawing coordinates use Double. Labels and export retain the original Decimal.
    private func bounds(_ rows: [PeriodRow]) -> ClosedRange<Double> {
        let values = rows.compactMap(\.value).map { NSDecimalNumber(decimal: $0).doubleValue }
            + rows.compactMap(\.target).map { Double($0) }
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let padding = max(100, (high - low) * 0.15, high * 0.02)
        return max(0, low - padding)...(high + padding)
    }

    private func label(_ day: Day) -> String {
        switch model.period {
        case .day: return day == model.session.today ? "今天" : day.weekdayLabel
        case .week: return "\(day.month)/\(day.day)"
        case .month: return String(day.month)
        }
    }

    @ChartContentBuilder
    private func marks(_ row: PeriodRow, at index: Int) -> some ChartContent {
        let position = Double(index)
        let selected = row.id == model.selected?.id
        if selected {
            RectangleMark(xStart: .value("开始", position - 0.46), xEnd: .value("结束", position + 0.46))
                .foregroundStyle(LedgerInk.blue.opacity(0.06))
        }
        if let target = row.target, let segment = row.targetSegment {
            LineMark(x: .value("日期", position), y: .value("目标", Double(target)),
                     series: .value("目标段", "goal." + segment.iso))
                .foregroundStyle(targetColor).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            PointMark(x: .value("日期", position), y: .value("目标", Double(target)))
                .symbol { targetColor.frame(width: 6, height: 1.5) }
        }
        if let value = row.value {
            let kcal = NSDecimalNumber(decimal: value).doubleValue
            if let segment = row.segment {
                LineMark(x: .value("日期", position), y: .value("摄入", kcal), series: .value("摄入段", segment.iso))
                    .foregroundStyle(LedgerInk.blue).lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            PointMark(x: .value("日期", position), y: .value("摄入", kcal))
                .symbol {
                    Circle().fill(row.point == .solid ? LedgerInk.blue : LedgerInk.paper)
                        .overlay(Circle().stroke(row.point == .solid ? LedgerInk.paper : LedgerInk.muted, lineWidth: 2))
                        .frame(width: 11, height: 11)
                        .padding(3).overlay(Circle().stroke(LedgerInk.blue, lineWidth: selected ? 2 : 0))
                }
        }
    }
}
