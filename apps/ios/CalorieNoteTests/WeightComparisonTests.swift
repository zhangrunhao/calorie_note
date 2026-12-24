import Foundation
import Testing

struct WeightComparisonTests {
    @Test func requiresBothValues() {
        #expect(WeightComparison(grams: nil, previousWeight: 64) == nil)
        #expect(WeightComparison(grams: 64000, previousWeight: nil) == nil)
    }

    @Test func roundsOnlyTheAbsoluteDifference() {
        let previous = Decimal(63605) / 1000
        #expect(WeightComparison(grams: 63600, previousWeight: previous)?.spokenLabel == "下降 0.01 kg")
        #expect(WeightComparison(grams: 63610, previousWeight: previous)?.spokenLabel == "上升 0.01 kg")
        for mean in [Decimal(63597), Decimal(63603)] {
            #expect(WeightComparison(grams: 63600, previousWeight: mean / 1000)?.spokenLabel == "持平")
        }
    }
}
