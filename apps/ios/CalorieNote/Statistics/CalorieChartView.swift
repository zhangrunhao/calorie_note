import Charts
import SwiftUI

extension WeeklyRow {
    var calorieLabel: String { calories?.formatted(.number.precision(.fractionLength(0...1))) ?? "—" }
    var weightLabel: String { weight?.formatted(.number.precision(.fractionLength(0...2))) ?? "—" }
    var spokenLabel: String {
        "\(range.dateLabel)，日均热量 \(calorieLabel) kcal，计入 \(calorieDays) 天，平均体重 \(weightLabel) kg，称重 \(weightDays) 天"
    }
}

struct CalorieChartView: View {
    let rows: [WeeklyRow]
    let axes: WeeklyAxes
    let today: Day
    let open: (WeeklyRow) -> Void
    private let orange = Color(red: 0.88, green: 0.46, blue: 0.13)

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                RoundedRectangle(cornerRadius: 3).fill(LedgerInk.blue).frame(width: 10, height: 15)
                Text("日均热量 kcal")
                Spacer()
                orange.frame(width: 22, height: 2).overlay {
                    Circle().fill(LedgerInk.paper).stroke(orange, lineWidth: 2).frame(width: 8, height: 8)
                }
                Text("平均体重 kg")
            }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
            GeometryReader { geometry in
                let width = max(1, geometry.size.width - 84) / CGFloat(max(1, rows.count))
                HStack(spacing: 4) {
                    ticks(axes.calories, alignment: .trailing)
                    plot(width: width)
                        .overlay { targets }
                        .overlay(alignment: .bottom) { dates(width: width).offset(y: 24) }
                    ticks(axes.weight, alignment: .leading)
                }
            }.padding(.bottom, 30)
        }
        .padding(.vertical, 6)
    }

    private func ticks(_ range: ClosedRange<Decimal>, alignment: Alignment) -> some View {
        GeometryReader { geometry in
            ForEach(0...4, id: \.self) { index in
                let value = range.lowerBound + (range.upperBound - range.lowerBound) * Decimal(index) / 4
                Text(value.formatted(.number.precision(.fractionLength(0...1))))
                    .font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: 38, alignment: alignment)
                    .position(x: 19, y: geometry.size.height * CGFloat(4 - index) / 4)
            }
        }.frame(width: 38).foregroundStyle(LedgerInk.muted)
    }

    private var targets: some View {
        HStack(spacing: 0) {
            ForEach(rows) { row in
                Button { open(row) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(row.spokenLabel)
                    .accessibilityHint("查看周月历")
                    .accessibilityIdentifier("stats.point.\(row.id.iso)")
            }
        }
    }

    private func dates(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                let label = row.range.contains(today) ? "本周" : "\(row.id.month)/\(row.id.day)"
                Text(label).font(.caption2).lineLimit(1).minimumScaleFactor(0.65)
                    .fixedSize().foregroundStyle(row.range.contains(today) ? LedgerInk.blue : LedgerInk.muted)
                    .opacity(width < 30 && (rows.count - index).isMultiple(of: 2) ? 0 : 1)
                    .frame(width: width)
            }
        }
    }

    private func plot(width: CGFloat) -> some View {
        Chart {
            ForEach(0...4, id: \.self) { tick in
                RuleMark(y: .value("刻度", Double(tick) / 4))
                    .foregroundStyle(LedgerInk.line).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if let calories = row.calories {
                    BarMark(x: .value("周", Double(index)), y: .value("日均热量", height(calories, in: axes.calories)),
                            width: .fixed(min(48, width * 0.58)))
                        .foregroundStyle(LedgerInk.blue.opacity(index == rows.count - 1 ? 1 : 0.72))
                        .cornerRadius(4)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if let weight = row.weight, let segment = row.weightSegment {
                    let level = height(weight, in: axes.weight)
                    LineMark(x: .value("周", Double(index)), y: .value("平均体重", level),
                             series: .value("连续称重周", segment.iso))
                        .foregroundStyle(orange).lineStyle(StrokeStyle(lineWidth: 2.5))
                    PointMark(x: .value("周", Double(index)), y: .value("平均体重", level))
                        .symbol {
                            Circle().fill(LedgerInk.paper).overlay(Circle().stroke(orange, lineWidth: 2.5))
                                .frame(width: 9, height: 9)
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
