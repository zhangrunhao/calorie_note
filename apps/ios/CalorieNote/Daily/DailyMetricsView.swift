import SwiftUI

struct DailyMetricsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let snapshot: DaySnapshot
    let editWeight: () -> Void
    let editSleep: () -> Void

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let outline = RoundedRectangle(cornerRadius: 16)
        layout {
            metric("今日体重", icon: "scalemass", value: snapshot.primaryWeight.map { "\($0.kilograms) kg" },
                   placeholder: "点击记录", action: editWeight)
                .accessibilityIdentifier("weight.open")
            LedgerInk.line.frame(width: stacked ? nil : 1, height: stacked ? 1 : 32)
                .accessibilityHidden(true)
            metric("昨晚睡眠", icon: "moon.stars", value: snapshot.detail.sleep.map { DayDetail.sleepLabels[$0] },
                   placeholder: "未记录", action: editSleep)
                .accessibilityIdentifier("sleep.open")
        }
        .background(.white, in: outline)
        .overlay(outline.strokeBorder(LedgerInk.blue.opacity(0.2)))
    }

    private func metric(_ title: String, icon: String, value: String?, placeholder: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.title3).foregroundStyle(LedgerInk.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(LedgerInk.muted)
                    Text(value ?? placeholder).font(.headline.bold()).monospacedDigit()
                        .foregroundStyle(value == nil ? LedgerInk.blue : LedgerInk.navy)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(LedgerInk.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? placeholder)
    }
}
