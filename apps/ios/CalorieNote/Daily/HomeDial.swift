import Foundation

enum HomeStyle: String, CaseIterable {
    case ring, arc

    static let fallback = HomeStyle.ring

    static func resolve(_ raw: String?) -> HomeStyle {
        raw.flatMap(HomeStyle.init(rawValue:)) ?? fallback
    }

    static func storageKey(testID: UUID?) -> String {
        let key = "home.summaryStyle"
        return testID.map { "\(key).\($0.uuidString)" } ?? key
    }

    static var currentKey: String {
        #if CALORIE_TESTING
        // StoreLocation rejects missing or invalid IDs before the ledger view is created.
        guard let raw = ProcessInfo.processInfo.environment["CALORIE_TEST_ID"], let run = UUID(uuidString: raw) else {
            preconditionFailure("A test ledger ID is required")
        }
        return storageKey(testID: run)
        #else
        return storageKey(testID: nil)
        #endif
    }

    var title: String {
        switch self {
        case .ring: "餐盘圆环"
        case .arc: "半弧刻度"
        }
    }
}

struct HomeDial {
    let base: Double
    let excess: Double

    init?(summary: DaySummary) {
        guard let known = summary.known, let target = summary.target, target > 0 else { return nil }
        let goal = Decimal(target)
        let scale = max(known, goal)
        base = NSDecimalNumber(decimal: min(known, goal) / scale).doubleValue
        excess = NSDecimalNumber(decimal: max(known - goal, 0) / scale).doubleValue
    }
}
