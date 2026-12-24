import Foundation

enum WeightTag: String, CaseIterable, Sendable {
    case morning, night
    var title: String { self == .morning ? "晨重" : "晚重" }
}

struct WeightEntry: Equatable, Sendable {
    struct Invalid: Error {}

    let id: UUID
    let day: Day
    let grams: Int64
    let tag: WeightTag?
    let createdAt: Int64
    let updatedAt: Int64

    var kilograms: String { String(describing: Decimal(grams) / 1000) }

    static func parseGrams(_ text: String) throws -> Int64 {
        let separator = Locale.current.decimalSeparator ?? "."
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: separator, with: ".")
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw Invalid()
        }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= 2 else { throw Invalid() }
        // Append decimal digits rather than rounding a floating point kilogram value.
        let digits = String(parts[0]) + fraction + String(repeating: "0", count: 3 - fraction.count)
        guard let grams = Int64(digits), grams > 0 else { throw Invalid() }
        return grams
    }
}

extension Array where Element == WeightEntry {
    var averageWeight: (kilograms: Decimal?, count: Int) {
        guard !isEmpty else { return (nil, 0) }
        let grams = reduce(Decimal.zero) { $0 + Decimal($1.grams) }
        return (grams / Decimal(count) / 1000, count)
    }

    var primaryWeight: WeightEntry? { first { $0.tag == nil || $0.tag == .morning } }
}
