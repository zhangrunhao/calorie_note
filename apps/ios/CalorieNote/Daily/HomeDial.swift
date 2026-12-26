import Foundation

enum HomeStyle: String, CaseIterable {
    case ring, arc

    static let fallback = HomeStyle.ring

    static func resolve(_ raw: String?) -> HomeStyle {
        raw.flatMap(HomeStyle.init(rawValue:)) ?? fallback
    }

    var title: String {
        switch self {
        case .ring: "餐盘圆环"
        case .arc: "半弧刻度"
        }
    }
}

enum HomePreference: String {
    case style = "home.summaryStyle"
    case sleep = "home.showSleep"
    case autoUpload = "backup.autoUpload"

    func storageKey(testID: UUID?) -> String {
        testID.map { "\(rawValue).\($0.uuidString)" } ?? rawValue
    }

    var currentKey: String {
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
}

extension DaySummary {
    var homeIntake: Decimal { known ?? 0 }
    var homeBalance: Decimal? { known == nil ? target.map { Decimal($0) } : balance }
}

struct HomeDial {
    static let ticks = 0...16
    static func isLongTick(_ index: Int) -> Bool { index.isMultiple(of: 4) }

    let base: Double
    let excess: Double
    let roundedEnd: Bool

    init?(summary: DaySummary) {
        let known = summary.homeIntake
        guard known > 0 else {
            base = 0
            excess = 0
            roundedEnd = false
            return
        }
        guard let target = summary.target, target > 0 else { return nil }
        let goal = Decimal(target)
        roundedEnd = known < goal
        let scale = max(known, goal)
        base = NSDecimalNumber(decimal: min(known, goal) / scale).doubleValue
        excess = NSDecimalNumber(decimal: max(known - goal, 0) / scale).doubleValue
    }
}
