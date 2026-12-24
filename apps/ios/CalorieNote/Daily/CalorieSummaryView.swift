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
                    // Leave the circle clear when either inner reading exceeds four digits.
                    if let known = summary.known, known < 10_000, abs(summary.balance ?? 0) < 10_000 {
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
    private var tone: Color { summary.level?.ink ?? LedgerInk.navy }
    private var intakeTone: Color { summary.balance == nil ? tone : LedgerInk.navy }

    private var knownValue: String {
        guard summary.known != nil else { return summary.unknown > 0 ? "热量未填" : "暂无记录" }
        if summary.balance == nil, let level = summary.level { return "kcal，\(level.title)" }
        return "kcal"
    }

    private var known: some View {
        Text(summary.known?.formatted() ?? "—")
            .monospacedDigit()
            .accessibilityIdentifier("\(prefix).known")
            .accessibilityValue(knownValue)
    }

    private var unit: some View {
        Text("kcal").font(.footnote.bold()).fixedSize().accessibilityHidden(true)
    }

    private func intake(_ font: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            known.font(font)
            if summary.known != nil { unit }
        }
        .foregroundStyle(summary.known == nil ? LedgerInk.muted : intakeTone)
    }

    @ViewBuilder private var missing: some View {
        if summary.unknown > 0 {
            Text("\(summary.unknown) 笔热量未填，未计入").foregroundStyle(LedgerInk.amber)
        }
    }

    private func difference(_ balance: Decimal, centered: Bool, font: Font) -> some View {
        let title = balance < 0 ? "超出" : "剩余"
        let amount = abs(balance).formatted()
        return VStack(alignment: centered ? .center : .leading, spacing: 2) {
            Text(title).font(.subheadline.bold()).foregroundStyle(LedgerInk.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(amount).font(font).monospacedDigit().tracking(-1)
                unit
            }
            .foregroundStyle(tone)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("\(prefix).balance")
        .accessibilityLabel("\(title) \(amount) kcal")
        .accessibilityValue(summary.level?.title ?? "")
    }

    private func ring(_ dial: HomeDial) -> some View {
        HStack(spacing: 16) {
            VStack(spacing: 2) {
                Text(intakeTitle).foregroundStyle(LedgerInk.muted)
                known.font(.system(size: 32 * scale, weight: .bold)).tracking(-0.8)
                unit.foregroundStyle(summary.balance == nil ? tone : LedgerInk.muted)
            }
            .foregroundStyle(intakeTone)
            .font(.footnote.bold())
            .frame(width: 144 * scale, height: 144 * scale)
            .background { HomeDialView(dial: dial, style: .ring, tone: tone) }
            .frame(maxWidth: .infinity)
            Group {
                if let balance = summary.balance {
                    difference(balance, centered: false, font: .system(size: 34 * scale, weight: .bold))
                } else {
                    missing
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func arc(_ dial: HomeDial) -> some View {
        VStack(spacing: 12 * scale) {
            ZStack(alignment: .bottom) {
                HomeDialView(dial: dial, style: .arc, tone: tone)
                    .frame(width: 216 * scale, height: 108 * scale)
                if let balance = summary.balance {
                    difference(balance, centered: true, font: .system(size: 36 * scale, weight: .bold))
                } else {
                    VStack(spacing: 2) {
                        Text(intakeTitle).foregroundStyle(LedgerInk.muted)
                        intake(.system(size: 32 * scale, weight: .bold))
                    }
                }
            }
            if summary.balance != nil {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(intakeTitle).foregroundStyle(LedgerInk.muted)
                    intake(.headline)
                }
            } else {
                missing
            }
        }
    }

    // Large type or long numbers need the whole line rather than a fixed space inside the dial.
    private func expanded(_ dial: HomeDial) -> some View {
        VStack(spacing: 8) {
            HomeDialView(dial: dial, style: style, tone: tone)
                .frame(width: style == .ring ? 120 : 240, height: 120)
            Text(intakeTitle).foregroundStyle(LedgerInk.muted)
            intake(.title2.bold())
            if let balance = summary.balance {
                difference(balance, centered: true, font: .title2.bold())
            }
            missing
        }
        .multilineTextAlignment(.center)
    }

    private var plain: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(intakeTitle).font(.headline)
                    intake(summary.known == nil ? .headline : .title.bold())
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(intakeTitle).font(.headline)
                    intake(.title.bold())
                }
            }
            if summary.target == nil { Text("未设热量目标").foregroundStyle(LedgerInk.muted) }
            missing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
