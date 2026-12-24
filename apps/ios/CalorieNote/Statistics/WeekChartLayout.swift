import Foundation

/// Coordinates are local to the plot, excluding both vertical axes.
struct WeekChartLayout {
    let step: CGFloat
    let count: Int
    let labelIndices: [Int]

    init(width: CGFloat, count: Int, labelWidth: CGFloat = 34) {
        self.count = max(1, count)
        step = max(1, width) / CGFloat(self.count)
        let interval = max(1, Int(ceil(labelWidth / step)))
        labelIndices = Array(stride(from: count - 1, through: 0, by: -interval))
    }

    var barWidth: CGFloat { min(40, step * 0.62) }

    func center(of index: Int) -> CGFloat { (CGFloat(index) + 0.5) * step }

    func index(at position: CGFloat) -> Int { min(count - 1, max(0, Int(position / step))) }

    func showsPoint(at index: Int, rows: [WeeklyRow], selection: Day?) -> Bool {
        guard rows[index].weight != nil else { return false }
        if step >= 16 || rows[index].id == selection { return true }
        // A line segment consisting of one week is otherwise invisible.
        return (index == 0 || rows[index - 1].weight == nil)
            && (index == rows.count - 1 || rows[index + 1].weight == nil)
    }
}
