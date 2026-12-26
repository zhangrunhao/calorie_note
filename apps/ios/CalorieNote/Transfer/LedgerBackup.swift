import Foundation

/// The sole allowlist for JSON keys, SQLite columns, and the six tables replaced on restore.
enum BackupTable: String, CaseIterable, Sendable {
    case entries, templates, weights, details, rules, preferences

    var table: String {
        switch self {
        case .entries: "food_entries"
        case .templates: "food_templates"
        case .weights: "weight_entries"
        case .details: "daily_details"
        case .rules: "calorie_rules"
        case .preferences: "preferences"
        }
    }

    var fields: [String] {
        let keys: [String] = switch self {
        case .entries: ["id", "recordDate", "name", "kcal", "portion", "categoryCode", "note"]
        case .templates: ["id", "name", "defaultPortion", "defaultKcal", "categoryCode", "addedOrder"]
        case .weights: ["id", "recordDate", "weightG", "tagCode"]
        case .details: ["recordDate", "sleepQuality", "workoutNote", "note", "targetOverrideKcal", "calorieStatsMode"]
        case .rules: ["effectiveDate", "targetKcal", "thresholdDeltaKcal"]
        case .preferences: ["id", "defaultWeightTag", "statsWeightTag"]
        }
        return keys + ["createdAt", "updatedAt"]
    }

    var softDeletes: Bool { self == .entries || self == .templates || self == .weights }
}

/// Unlike Swift String equality, ledger identity must distinguish canonically equivalent UTF-8.
enum BackupValue: Hashable, Sendable {
    case null, integer(Int64), text(String)

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.text(let left), .text(let right)): left.utf8.elementsEqual(right.utf8)
        case (.integer(let left), .integer(let right)): left == right
        case (.null, .null): true
        default: false
        }
    }

    var json: Any {
        switch self {
        case .integer(let value): value
        case .text(let value): value
        case .null: NSNull()
        }
    }

    init(json: Any) throws {
        if json is NSNull { self = .null } else if let text = json as? String {
            self = .text(text)
        } else if let number = json as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let value = Int64(number.stringValue) {
            self = .integer(value)
        } else {
            throw LedgerBackup.Invalid()
        }
    }
}

struct LedgerBackup: Equatable, Sendable {
    struct Invalid: Error {}
    struct TooNew: Error {}
    enum Version: Int64, Sendable { case version1 = 1, version2, version3 }
    typealias Record = [String: BackupValue]
    private typealias Object = [String: Any]
    private static let type = "calorie-note.backup"
    let createdAt: Int64
    let tables: [BackupTable: [Record]]

    init(createdAt: Int64, tables: [BackupTable: [Record]]) throws {
        self.createdAt = createdAt
        var result: [BackupTable: [Record]] = [:]
        for table in BackupTable.allCases {
            guard let rows = tables[table] else { throw Invalid() }
            result[table] = try table.validated(rows, version: .version3)
        }
        self.tables = result
    }

    func sameLedger(as other: Self) -> Bool { tables == other.tables }

    func encoded() throws -> Data {
        var root: Object = ["type": Self.type, "version": Version.version3.rawValue, "createdAt": createdAt]
        for (table, records) in tables {
            let rows = records.map { $0.mapValues(\.json) }
            if table == .preferences { root[table.rawValue] = rows.first } else { root[table.rawValue] = rows }
        }
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    static func decode(_ data: Data) throws -> Self {
        try decodeSource(data).ledger
    }

    static func decodeSource(_ data: Data) throws -> (version: Version, ledger: Self) {
        // JSONSerialization also auto-detects BOM-less UTF-16/32, which can look like UTF-8 with NULs.
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil,
              let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              root["type"] as? String == type else { throw Invalid() }
        let number = try BackupHeader.version(in: data, root: root)
        guard number <= Version.version3.rawValue else { throw TooNew() }
        guard let version = Version(rawValue: number),
              let time = root["createdAt"],
              case .integer(let stamp) = try BackupValue(json: time),
              root.count == 3 + BackupTable.allCases.count else { throw Invalid() }
        var tables: [BackupTable: [Record]] = [:]
        var keys = root.count
        for table in BackupTable.allCases {
            let rows: [Object]
            if table == .preferences {
                guard let object = root[table.rawValue] as? Object else { throw Invalid() }
                rows = [object]
            } else {
                guard let array = root[table.rawValue] as? [Object] else { throw Invalid() }
                rows = array
            }
            keys += rows.count * table.fields.count
            tables[table] = try rows.map { try $0.mapValues(BackupValue.init(json:)) }
        }
        guard try countKeys(data) == keys else { throw Invalid() }
        if version != .version3 {
            // Validate all original rows before removing readings or resetting old choices.
            for (table, rows) in tables { _ = try table.validated(rows, version: version) }
            tables[.weights]?.removeAll { $0["tagCode"] == .text("night") }
            tables[.details] = tables[.details]?.map { row in
                var detail = row
                detail["calorieStatsMode"] = .text("auto")
                return detail
            }
        }
        return (version, try Self(createdAt: stamp, tables: tables))
    }

    // Foundation accepts trailing commas, coalesces duplicate keys and can turn 1.0 into 1.
    // Count only unquoted separators and require integer syntax for every numeric value.
    private static func countKeys(_ data: Data) throws -> Int {
        var quoted = false
        var escaped = false
        var comma = false
        var count = 0
        for byte in data {
            if escaped { escaped = false; continue }
            if byte == 34 { quoted.toggle(); comma = false; continue }
            if quoted { escaped = byte == 92; continue }
            switch byte {
            case 9, 10, 13, 32: continue
            case 58: count += 1
            case 46, 69, 101: throw Invalid() // decimal point, E or e (booleans are also invalid)
            case 93, 125: guard !comma else { throw Invalid() }
            default: break
            }
            comma = byte == 44
        }
        return count
    }
}
