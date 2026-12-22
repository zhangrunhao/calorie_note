struct MealBarScale {
    let maximum: Int64

    init(kcals: [Int64?]) {
        maximum = kcals.reduce(0) { max($0, $1 ?? 0) }
    }

    func fraction(for kcal: Int64?) -> Double? {
        guard maximum > 0, let kcal, kcal > 0 else { return nil }
        return Double(kcal) / Double(maximum)
    }
}
