import Foundation

/// A single entry's share of the selected day's target, independent of the daily grade.
struct MealShare: Equatable {
    enum Tone { case blue, yellow, red }

    let fraction: Double
    let tone: Tone

    static func fadeStart(for width: CGFloat) -> CGFloat {
        width - min(18, width / 4)
    }

    init?(kcal: Int64?, target: Int64?) {
        guard let kcal, kcal > 0, let target, target > 0 else { return nil }

        // Compare before rounding or clipping. Decimal avoids overflow for large Int64 values.
        let amount = Decimal(kcal) * 100
        let goal = Decimal(target)
        if amount > goal * 60 {
            tone = .red
        } else if amount > goal * 40 {
            tone = .yellow
        } else {
            tone = .blue
        }
        fraction = Double(min(kcal, target)) / Double(target)
    }
}
