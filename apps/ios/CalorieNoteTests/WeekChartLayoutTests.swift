import Foundation
import Testing

struct WeekChartLayoutTests {
    @Test(arguments: [1, 3, 8, 20, 52])
    func centersAndHitTesting(count: Int) {
        for width: CGFloat in [241, 277.5, 699] {
            let layout = WeekChartLayout(width: width, count: count)
            #expect(layout.index(at: -12) == 0)
            #expect(layout.index(at: width + 30) == count - 1)
            #expect(layout.index(at: width) == count - 1)
            for index in 0..<count {
                let center = layout.center(of: index)
                #expect(layout.index(at: center) == index)
                #expect(layout.index(at: center - layout.step * 0.49) == index)
                #expect(layout.index(at: center + layout.step * 0.49) == index)
                #expect(center > 0 && center < width)
            }
            #expect(layout.barWidth < layout.step && layout.barWidth <= 40)
            if count == 1 { #expect(layout.center(of: 0) == width / 2) }
        }
    }

    @Test func densityAndSparsePoints() throws {
        let narrow = WeekChartLayout(width: 256, count: 52)
        let wide = WeekChartLayout(width: 710, count: 52)
        let largeText = WeekChartLayout(width: 256, count: 52, labelWidth: 64)
        #expect(largeText.labelIndices.count < narrow.labelIndices.count)
        let centers = largeText.labelIndices.map { largeText.center(of: $0) }
        for (right, left) in zip(centers, centers.dropFirst()) { #expect(right - left >= 64) }
        #expect(narrow.labelIndices.count < wide.labelIndices.count)
        #expect(wide.labelIndices.count < 52)
        #expect(WeekChartLayout(width: 280, count: 1).labelIndices == [0])
        let first = try Day("2025-12-22")
        let weights = try [0, 3, 4, 5, 51].map { index in
            WeightEntry(id: UUID(), day: try first.adding(days: index * 7), grams: 64_000,
                        tag: nil, createdAt: 0, updatedAt: 0)
        }
        let rows = try WeeklySeries.rows(in: first...first.adding(days: 363), days: [], weights: weights)
        for index in [0, 51] {
            #expect(narrow.showsPoint(at: index, rows: rows, selection: nil))
        }
        #expect(!narrow.showsPoint(at: 4, rows: rows, selection: nil))
        #expect(narrow.showsPoint(at: 4, rows: rows, selection: rows[4].id))
        #expect(!narrow.showsPoint(at: 2, rows: rows, selection: rows[2].id))
        #expect(WeekChartLayout(width: 300, count: 8).showsPoint(at: 4, rows: rows, selection: nil))
    }
}
