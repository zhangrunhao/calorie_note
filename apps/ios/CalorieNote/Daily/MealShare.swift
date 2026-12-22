import Foundation

/// A single entry's share of the selected day's target, independent of the daily grade.
struct MealShare: Equatable {
    enum Tone { case blue, yellow, red }

    let fraction: Double
    let tone: Tone

    init?(kcal: Int64?, target: Int64?) {
        guard let kcal, kcal > 0, let target, target > 0 else { return nil }

        // Compare before rounding or clipping. Decimal avoids overflow for large Int64 values.
        let amount = Decimal(kcal) * 100
        let goal = Decimal(target)
        if amount > goal * 65 {
            tone = .red
        } else if amount > goal * 50 {
            tone = .yellow
        } else {
            tone = .blue
        }
        fraction = Double(min(kcal, target)) / Double(target)
    }
}
