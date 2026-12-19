import SwiftUI

extension Level {
    var ink: Color {
        switch self {
        case .green: Color(red: 0.04, green: 0.39, blue: 0.23)
        case .yellow: Color(red: 0.52, green: 0.34, blue: 0.02)
        case .red: Color(red: 0.68, green: 0.16, blue: 0.12)
        }
    }

    var title: String {
        switch self {
        case .green: "达标"
        case .yellow: "轻微偏航"
        case .red: "特殊场景"
        }
    }
}

struct CalorieSummaryView: View {
    let summary: DaySummary
    var compact = false
    var onSetGoal: (() -> Void)?

    var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("合计")
                    amount
                    Text("kcal")
                }.font(.headline)
                feedback.font(.subheadline.weight(.medium))
            }
        } else {
            VStack(spacing: 14) {
                LedgerInk.navy.frame(height: 2)
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(summary.unknown > 0 ? "已知热量" : "已摄入").font(.headline)
                        grade
                    }
                    Spacer(minLength: 12)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        amount.font(.system(size: 60, weight: .semibold)).tracking(-2)
                        Text("kcal").font(.subheadline.bold())
                    }.foregroundStyle(LedgerInk.blue)
                }
                if let target = summary.target, let known = summary.known {
                    meter(total: known, target: target)
                }
                HStack(alignment: .firstTextBaseline) {
                    Button { onSetGoal?() } label: {
                        HStack(spacing: 4) {
                            Text(summary.target.map { "目标 \($0.formatted())" } ?? "设置目标")
                            Image(systemName: "chevron.right").font(.caption)
                        }.foregroundStyle(LedgerInk.blue).frame(minHeight: 44)
                    }.accessibilityIdentifier("goal.open")
                    Spacer(minLength: 0)
                    feedback
                }.font(.subheadline.weight(.semibold))
            }
            .contentShape(Rectangle())
            .onTapGesture { onSetGoal?() }
            .padding(.bottom, 12)
        }
    }

    private var amount: some View {
        Text(summary.known?.formatted() ?? "—")
            .monospacedDigit()
            .minimumScaleFactor(0.45)
            .accessibilityIdentifier(compact ? "entry.known" : "day.known")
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

    @ViewBuilder private var feedback: some View {
        if summary.unknown > 0 {
            Text("\(summary.unknown) 笔热量未填，未计入").foregroundStyle(LedgerInk.amber)
        } else if let balance = summary.balance {
            Text("\(balance < 0 ? "超出" : "剩余") \(abs(balance).formatted()) kcal")
                .foregroundStyle(balance < 0 ? tone : LedgerInk.blue)
        } else if summary.target == nil {
            Text("未设热量目标").foregroundStyle(LedgerInk.muted)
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
                    tone.frame(width: geo.size.width - pin).offset(x: pin)
                }
                LedgerInk.navy.frame(width: 2, height: 15).offset(x: max(0, pin - 2))
            }
        }.frame(height: 11).accessibilityHidden(true)
    }
}
