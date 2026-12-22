import Testing

struct MealBarScaleTests {
    @Test func scalesWithinSelectedDay() {
        let values: [Int64?] = [400, 400, 200, 0, nil]
        let scale = MealBarScale(kcals: values)
        let fractions = values.map { scale.fraction(for: $0) }
        #expect(fractions == [1, 1, 0.5, nil, nil])
    }

    @Test func removingMaximum() {
        var values: [Int64?] = [400, 200, 0, nil]
        let first = MealBarScale(kcals: values)
        #expect(first.fraction(for: 200) == 0.5)
        values.removeFirst()
        let next = MealBarScale(kcals: values)
        #expect(next.fraction(for: 200) == 1)
    }

    @Test func noPositiveCalories() {
        let days: [[Int64?]] = [[], [nil, nil], [0, 0], [nil, 0]]
        for values in days {
            let scale = MealBarScale(kcals: values)
            #expect(scale.fraction(for: nil) == nil)
            #expect(scale.fraction(for: 0) == nil)
            #expect(scale.fraction(for: 1) == nil)
        }
    }
}
