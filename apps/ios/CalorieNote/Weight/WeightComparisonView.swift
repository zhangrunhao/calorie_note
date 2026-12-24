import SwiftUI

struct WeightComparisonView: View {
    let comparison: WeightComparison

    var body: some View {
        label.monospacedDigit().accessibilityLabel(comparison.spokenLabel)
    }

    @ViewBuilder private var label: some View {
        switch comparison {
        case .increase(let amount): Text(verbatim: "↑ \(amount) kg").foregroundStyle(Level.red.ink)
        case .decrease(let amount): Text(verbatim: "↓ \(amount) kg").foregroundStyle(Level.green.ink)
        case .steady: Text("—").foregroundStyle(LedgerInk.muted)
        }
    }
}
