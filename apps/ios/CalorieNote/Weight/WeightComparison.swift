import Foundation

enum WeightComparison: Equatable, Sendable {
    case increase(Decimal), decrease(Decimal), steady

    init?(grams: Int64?, previousWeight: Decimal?) {
        guard let grams, let previousWeight else { return nil }
        let change = Decimal(grams) / 1000 - previousWeight
        var magnitude = abs(change)
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &magnitude, 2, .plain)
        if rounded == 0 {
            self = .steady
        } else {
            self = change > 0 ? .increase(rounded) : .decrease(rounded)
        }
    }

    var spokenLabel: String {
        switch self {
        case .increase(let amount): "上升 \(amount) kg"
        case .decrease(let amount): "下降 \(amount) kg"
        case .steady: "持平"
        }
    }
}
