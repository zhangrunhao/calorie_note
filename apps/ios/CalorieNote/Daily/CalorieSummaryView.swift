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
    let style: HomeStyle
    let prefix: String
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    var body: some View {
        Group {
            if let dial = HomeDial(summary: summary) {
                ViewThatFits(in: .horizontal) {
                    // Leave the circle clear when either inner reading exceeds five digits.
                    if let known = summary.known, known < 100_000, abs(summary.balance ?? 0) < 100_000 {
                        // Both layouts contribute to height; only the selected one is visible and spoken.
                        ZStack {
                            ring(dial).opacity(style == .ring ? 1 : 0).accessibilityHidden(style != .ring)
                            arc(dial).opacity(style == .arc ? 1 : 0).accessibilityHidden(style != .arc)
                        }
                    }
                    expanded(dial)
                }
            } else {
                plain
            }
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private var intakeTitle: String { summary.unknown > 0 ? "已知热量" : "已摄入" }
    private var tone: Color { summary.level?.ink ?? LedgerInk.amber }

    private var known: some View {
        Text(summary.known?.formatted() ?? "—")
            .monospacedDigit()
            .accessibilityIdentifier("\(prefix).known")
            .accessibilityValue(summary.known == nil ? (summary.unknown > 0 ? "热量未填" : "暂无记录") : "kcal")
    }

    private func target(short: Bool = false) -> some View {
        let text = summary.target.map { "目标 \($0.formatted())" }
        let label = text.map { $0 + " kcal" } ?? "未设热量目标"
        return Text(short ? text ?? label : label)
            .foregroundStyle(LedgerInk.muted)
            .accessibilityLabel(label)
            .accessibilityIdentifier("\(prefix).limit")
    }

    @ViewBuilder private var missing: some View {
        if summary.unknown > 0 {
            Text("\(summary.unknown) 笔热量未填，未计入").foregroundStyle(LedgerInk.amber)
        }
    }

    @ViewBuilder private var grade: some View {
        switch summary.level {
        case .green: Text("✓ 达标").foregroundStyle(tone)
        case .yellow: Text("↑ 轻微偏航").foregroundStyle(tone)
        case .red: Text("! 特殊场景").foregroundStyle(tone)
        case nil: EmptyView()
        }
    }

    private func difference(_ balance: Decimal, centered: Bool) -> some View {
        let title = balance < 0 ? "超出" : "剩余"
        let amount = abs(balance).formatted()
        return VStack(alignment: centered ? .center : .leading, spacing: 2) {
            Text(title).font(.subheadline.bold())
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(amount).font(.system(size: (centered ? 34 : 40) * scale, weight: .bold))
                    .monospacedDigit().tracking(-1)
                Text("kcal").font(.footnote.bold()).fixedSize()
            }
            .foregroundStyle(balance < 0 ? tone : LedgerInk.navy)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("\(prefix).balance")
        .accessibilityLabel("\(title) \(amount) kcal")
    }

    private func ring(_ dial: HomeDial) -> some View {
        HStack(spacing: 16) {
            VStack(spacing: 2) {
                Text(intakeTitle).foregroundStyle(LedgerInk.muted)
                known.font(.system(size: 27 * scale, weight: .bold)).tracking(-0.8)
                Text("kcal").foregroundStyle(LedgerInk.muted).accessibilityHidden(true)
            }
            .font(.footnote.bold())
            .padding(.horizontal, 16 * scale)
            .frame(minWidth: 134 * scale, minHeight: 134 * scale)
            .background { HomeDialView(dial: dial, style: .ring, tone: tone) }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                if let balance = summary.balance { difference(balance, centered: false) } else { missing }
                target()
                grade
            }
            .frame(maxWidth: .infinity)
        }
        .frame(minHeight: 146 * scale)
    }

    private func arc(_ dial: HomeDial) -> some View {
        VStack(spacing: 16 * scale) {
            ZStack(alignment: .bottom) {
                HomeDialView(dial: dial, style: .arc, tone: tone)
                    .frame(width: 208 * scale, height: 104 * scale)
                if let balance = summary.balance {
                    difference(balance, centered: true)
                } else {
                    VStack(spacing: 2) {
                        Text(intakeTitle)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            known.font(.system(size: 30 * scale, weight: .bold))
                            Text("kcal").font(.footnote.bold()).accessibilityHidden(true)
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                if summary.balance != nil {
                    HStack(spacing: 4) { Text(intakeTitle); known }
                } else {
                    missing
                }
                Spacer(minLength: 0)
                grade
                Spacer(minLength: 0)
                target(short: true)
            }
            .font(.footnote.bold())
        }
    }

    // Large type or long numbers need the whole line rather than a fixed space inside the dial.
    private func expanded(_ dial: HomeDial) -> some View {
        VStack(spacing: 8) {
            HomeDialView(dial: dial, style: style, tone: tone)
                .frame(width: style == .ring ? 120 : 240, height: 120)
            Text(intakeTitle)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                known.font(.title2.bold())
                Text("kcal").font(.footnote.bold()).fixedSize().accessibilityHidden(true)
            }
            if let balance = summary.balance {
                Text("\(balance < 0 ? "超出" : "剩余") \(abs(balance).formatted()) kcal")
                    .font(.headline).foregroundStyle(balance < 0 ? tone : LedgerInk.navy)
                    .accessibilityIdentifier("\(prefix).balance")
            }
            missing
            target()
            grade
        }
        .multilineTextAlignment(.center)
    }

    private var plain: some View {
        let intake = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(intakeTitle).font(.headline)
            known.font(summary.known == nil ? .headline : .title.bold())
                .foregroundStyle(summary.known == nil ? LedgerInk.muted : LedgerInk.blue)
            if summary.known != nil { Text("kcal").font(.footnote.bold()).accessibilityHidden(true) }
        }
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { intake.fixedSize(); Spacer(minLength: 12); target().fixedSize() }
                VStack(alignment: .leading, spacing: 8) { intake; target() }
            }
            missing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
