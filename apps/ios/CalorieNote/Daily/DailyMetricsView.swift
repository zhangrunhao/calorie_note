import SwiftUI

struct DailyMetricsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let snapshot: DaySnapshot
    let showSleep: Bool
    let editWeight: () -> Void
    let editSleep: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    weightButton(stacked: false)
                    if showSleep {
                        sleepButton(stacked: false)
                            .overlay(alignment: .leading) {
                                LedgerInk.line.frame(width: 1, height: 20)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                weightButton(stacked: true)
                if showSleep { sleepButton(stacked: true) }
            }
        }
        .buttonStyle(.plain)
        .background(Color(red: 0.92, green: 0.943, blue: 0.963), in: RoundedRectangle(cornerRadius: 12))
    }

    private var weightValueFont: Font { snapshot.primaryWeight == nil ? .headline : .title2.bold() }

    private func weightButton(stacked: Bool) -> some View {
        let comparison = snapshot.weightComparison
        let weight = snapshot.primaryWeight?.kilograms
        let value = weight.map { "\($0) kg" } ?? "点击记录"
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return Button(action: editWeight) {
            layout {
                Text("体重").font(.footnote.bold()).foregroundStyle(LedgerInk.muted)
                if let weight {
                    if stacked {
                        Text(value).font(.headline.bold()).monospacedDigit()
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(weight).font(weightValueFont).monospacedDigit()
                            Text("kg").font(.caption.bold()).foregroundStyle(LedgerInk.muted)
                        }
                    }
                } else {
                    Text("点击记录").font(weightValueFont).foregroundStyle(LedgerInk.blue)
                }
                if let comparison {
                    WeightComparisonView(comparison: comparison).font(.subheadline.bold())
                }
            }
            .fixedSize(horizontal: !stacked, vertical: true)
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("今日体重")
        .accessibilityValue([value, comparison?.spokenLabel].compactMap { $0 }.joined(separator: "，"))
        .accessibilityIdentifier("weight.open")
    }

    private func sleepButton(stacked: Bool) -> some View {
        let sleep = DayDetail.sleepLabels[snapshot.detail.sleep ?? 0]
        return Button(action: editSleep) {
            ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                if !stacked {
                    // Match the weight line's ascent and descent without shifting the sleep hit area.
                    Text(snapshot.primaryWeight == nil ? "点击记录" : "0")
                        .font(weightValueFont)
                        .fixedSize().frame(width: 0).hidden()
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("睡眠").font(.caption).foregroundStyle(LedgerInk.muted)
                    Text(sleep).font(.footnote.bold()).foregroundStyle(LedgerInk.navy.opacity(0.8))
                }
            }
            .padding(.vertical, stacked ? 0 : 6)
            .padding(.horizontal, 12)
            .frame(maxWidth: stacked ? .infinity : nil, minHeight: 48, alignment: .leading)
            .fixedSize(horizontal: !stacked, vertical: true)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("昨晚睡眠")
        .accessibilityValue(sleep)
        .accessibilityIdentifier("sleep.open")
    }
}
