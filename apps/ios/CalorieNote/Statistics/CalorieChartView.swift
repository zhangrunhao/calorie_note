import Charts
import SwiftUI

extension WeeklyRow {
    var calorieLabel: String { calories?.formatted(.number.precision(.fractionLength(0...1))) ?? "—" }
    var weightLabel: String { weight?.formatted(.number.precision(.fractionLength(0...2))) ?? "—" }
    var shortRange: String { "\(id.month)/\(id.day) – \(range.upperBound.month)/\(range.upperBound.day)" }
    var spokenLabel: String {
        "\(range.dateLabel)，日均热量 \(calorieLabel) kcal，计入 \(calorieDays) 天，平均体重 \(weightLabel) kg，称重 \(weightDays) 天"
    }
}

struct CalorieChartView: View {
    let result: WeeklyResult
    let today: Day
    let selection: Day?
    let select: (Day) -> Void
    let move: (Int) -> Void
    @ScaledMetric(relativeTo: .caption2) private var labelWidth: CGFloat = 34
    private let orange = Color(red: 0.88, green: 0.46, blue: 0.13)
    private var rows: [WeeklyRow] { result.rows }
    private var axes: WeeklyAxes { result.axes }

    var body: some View {
        VStack(spacing: selection == nil ? 16 : 40) {
            legend
            HStack(spacing: 4) {
                ticks(axes.calories, alignment: .trailing)
                GeometryReader { geometry in
                    let layout = WeekChartLayout(width: geometry.size.width, count: rows.count, labelWidth: labelWidth)
                    let index = rows.firstIndex { $0.id == selection }
                    ZStack {
                        if let index { cursor(index, layout: layout) }
                        if result.hasSamples {
                            plot(layout)
                        } else {
                            Text("暂无可统计数据").foregroundStyle(LedgerInk.muted)
                                .multilineTextAlignment(.center).padding(6).background(LedgerInk.paper)
                                .accessibilityIdentifier("stats.empty")
                        }
                        if let index {
                            yearInteraction(index, layout: layout)
                        } else {
                            recentInteraction(layout)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) { dates(layout).offset(y: 23) }
                }
                ticks(axes.weight, alignment: .leading)
            }
            .padding(.bottom, 32)
        }
        .padding(.vertical, 5)
    }

    private var legend: some View {
        HStack {
            RoundedRectangle(cornerRadius: 3).fill(LedgerInk.blue).frame(width: 10, height: 15)
            Text("日均热量 kcal")
            Spacer()
            orange.frame(width: 22, height: 2).overlay {
                Circle().fill(LedgerInk.paper).stroke(orange, lineWidth: 2).frame(width: 8, height: 8)
            }
            Text("平均体重 kg")
        }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
    }

    private func ticks(_ range: ClosedRange<Decimal>, alignment: Alignment) -> some View {
        GeometryReader { geometry in
            ForEach(0...4, id: \.self) { index in
                let value = range.lowerBound + (range.upperBound - range.lowerBound) * Decimal(index) / 4
                Text(value.formatted(.number.precision(.fractionLength(0...2))))
                    .font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: 38, alignment: alignment)
                    .position(x: 19, y: geometry.size.height * CGFloat(4 - index) / 4)
            }
        }
        .frame(width: 38).foregroundStyle(LedgerInk.muted)
        .opacity(result.hasSamples ? 1 : 0).accessibilityHidden(true)
    }

    private func recentInteraction(_ layout: WeekChartLayout) -> some View {
        HStack(spacing: 0) {
            ForEach(rows) { row in
                Button { select(row.id) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(row.spokenLabel)
                    .accessibilityHint("查看周月历")
                    .accessibilityIdentifier("stats.point.\(row.id.iso)")
            }
        }
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 10).onEnded { drag in
            let distance = drag.translation.width
            guard abs(distance) > max(18, abs(drag.translation.height)) else { return }
            let weeks = min(rows.count, max(1, Int((abs(distance) / layout.step).rounded())))
            move(distance > 0 ? -weeks : weeks)
        })
    }

    private func yearInteraction(_ index: Int, layout: WeekChartLayout) -> some View {
        Color.clear.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                select(rows[layout.index(at: gesture.location.x)].id)
            })
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("stats.plot")
            .accessibilityLabel("选择周")
            .accessibilityValue(rows[index].spokenLabel)
            .accessibilityHint("调整选择后，点下方周摘要查看月历")
            .accessibilityAdjustableAction { direction in
                let next = index + (direction == .increment ? 1 : -1)
                if rows.indices.contains(next) { select(rows[next].id) }
            }
    }

    private func cursor(_ index: Int, layout: WeekChartLayout) -> some View {
        GeometryReader { geometry in
            let center = layout.center(of: index)
            LedgerInk.navy.frame(width: 1).position(x: center, y: geometry.size.height / 2)
            Text(rows[index].shortRange).font(.caption.bold()).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4)
                .background(LedgerInk.navy, in: RoundedRectangle(cornerRadius: 7))
                .position(x: min(max(center, 40), geometry.size.width - 40), y: -19)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func dates(_ layout: WeekChartLayout) -> some View {
        GeometryReader { _ in
            ForEach(layout.labelIndices, id: \.self) { index in
                let row = rows[index]
                let label = row.range.contains(today) ? "本周" : "\(row.id.month)/\(row.id.day)"
                Text(label).font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    .frame(width: labelWidth).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(row.range.contains(today) ? LedgerInk.blue : LedgerInk.muted)
                    .position(x: layout.center(of: index), y: 7)
            }
        }.frame(height: 14).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func plot(_ layout: WeekChartLayout) -> some View {
        Chart {
            ForEach(0...4, id: \.self) { tick in
                RuleMark(y: .value("刻度", Double(tick) / 4))
                    .foregroundStyle(LedgerInk.line).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if let calories = row.calories {
                    BarMark(x: .value("周", Double(index)), y: .value("日均热量", height(calories, in: axes.calories)),
                            width: .fixed(layout.barWidth))
                        .foregroundStyle(LedgerInk.blue.opacity(row.id == (selection ?? rows.last?.id) ? 1 : 0.72))
                        .cornerRadius(min(4, layout.barWidth / 2))
                }
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if let weight = row.weight, let segment = row.weightSegment {
                    let level = height(weight, in: axes.weight)
                    LineMark(x: .value("周", Double(index)), y: .value("平均体重", level),
                             series: .value("连续称重周", segment.iso))
                        .foregroundStyle(orange).lineStyle(StrokeStyle(lineWidth: 2.5))
                    if layout.showsPoint(at: index, rows: rows, selection: selection) {
                        PointMark(x: .value("周", Double(index)), y: .value("平均体重", level))
                            .symbol {
                                Circle().fill(LedgerInk.paper).overlay(Circle().stroke(orange, lineWidth: 2.5))
                                    .frame(width: 8, height: 8)
                            }
                    }
                }
            }
        }
        .chartXScale(domain: -0.5...(Double(rows.count) - 0.5), range: .plotDimension(padding: 0))
        .chartYScale(domain: 0.0...1.0, range: .plotDimension(padding: 0))
        .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
        .accessibilityHidden(true)
    }

    private func height(_ value: Decimal, in range: ClosedRange<Decimal>) -> Double {
        NSDecimalNumber(decimal: (value - range.lowerBound) / (range.upperBound - range.lowerBound)).doubleValue
    }
}
