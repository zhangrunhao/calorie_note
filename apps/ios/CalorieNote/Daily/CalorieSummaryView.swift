import SwiftUI

extension Level {
    var ink: Color {
        switch self {
        case .green: Color(red: 0.04, green: 0.39, blue: 0.23)
        case .yellow: Color(red: 0.52, green: 0.34, blue: 0.02)
        case .red: Color(red: 0.68, green: 0.16, blue: 0.12)
        }
    }
}

struct CalorieSummaryView: View {
    let summary: DaySummary
    @ScaledMetric(relativeTo: .largeTitle) private var large = 46.0
    @ScaledMetric(relativeTo: .title) private var medium = 40.0

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let balance = summary.balance {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("已摄入")
                        consumed
                    }
                    Spacer(minLength: 0)
                    difference(balance)
                }
            } else {
                HStack {
                    Text(summary.unknown > 0 ? "已知热量" : "已摄入")
                    Spacer()
                    consumed
                }
            }
            if let target = summary.target, let known = summary.known {
                meter(total: known, target: target)
            }
            HStack {
                Text(summary.target.map { "目标 \($0.formatted()) kcal" } ?? "未设热量目标")
                    .foregroundStyle(LedgerInk.muted)
                Spacer()
                grade
            }
            if summary.unknown > 0 {
                Text("\(summary.unknown) 笔热量未填，未计入").foregroundStyle(LedgerInk.amber)
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.vertical, 16)
    }

    private var consumed: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(summary.known?.formatted() ?? "—")
                .font(.system(size: large, weight: .semibold)).monospacedDigit().tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.4)
                .accessibilityIdentifier("day.known")
            Text("kcal").font(.footnote.bold()).fixedSize()
        }.foregroundStyle(LedgerInk.blue)
    }

    private func difference(_ balance: Decimal) -> some View {
        let title = balance < 0 ? "超出" : "剩余"
        let amount = abs(balance).formatted()
        return VStack(alignment: .trailing, spacing: 4) {
            Text(title)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(amount).font(.system(size: medium, weight: .semibold)).monospacedDigit().tracking(-1)
                    .lineLimit(1).minimumScaleFactor(0.4)
                Text("kcal").font(.footnote.bold()).fixedSize()
            }.foregroundStyle(balance < 0 ? tone : LedgerInk.navy)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("day.balance")
        .accessibilityLabel("\(title) \(amount) kcal")
    }

    private var tone: Color { summary.level?.ink ?? LedgerInk.amber }

    @ViewBuilder private var grade: some View {
        switch summary.level {
        case .green: Text("✓ 达标").foregroundStyle(tone)
        case .yellow: Text("↑ 轻微偏航").foregroundStyle(tone)
        case .red: Text("! 特殊场景").foregroundStyle(tone)
        case nil: EmptyView()
        }
    }

    private func meter(total: Decimal, target: Int64) -> some View {
        let consumed = NSDecimalNumber(decimal: total).doubleValue
        let scale = max(consumed, Double(target))
        return GeometryReader { geo in
            let pin = geo.size.width * Double(target) / scale
            ZStack(alignment: .leading) {
                Path { path in
                    for tick in stride(from: 0, to: geo.size.width, by: 5) {
                        path.move(to: CGPoint(x: tick, y: 0))
                        path.addLine(to: CGPoint(x: tick, y: 11))
                    }
                }.stroke(LedgerInk.muted.opacity(0.4))
                LedgerInk.blue.frame(width: geo.size.width * consumed / scale)
                if consumed > Double(target) {
                    tone.frame(width: max(0, geo.size.width - pin)).offset(x: pin)
                }
                LedgerInk.navy.frame(width: 2, height: 15).offset(x: max(0, pin - 2))
            }
        }.frame(height: 11).accessibilityHidden(true)
    }
}
