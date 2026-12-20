import Foundation

extension BackupTable {
    func validated(_ records: [BackupV1.Record]) throws -> [BackupV1.Record] {
        let keys = fields
        guard self != .preferences || records.count == 1 else { throw BackupV1.Invalid() }
        var ids = Set<String>()
        var orders = Set<BackupValue>()
        var unique = Set<[BackupValue]>()
        var sorted: [(String, BackupV1.Record)] = []
        for row in records {
            try validate(row, keys: keys)
            if self == .templates {
                let spec = ["name", "defaultPortion", "defaultKcal", "categoryCode"].compactMap { row[$0] }
                guard unique.insert(spec).inserted, let order = row["addedOrder"], orders.insert(order).inserted
                else { throw BackupV1.Invalid() }
            }
            if self == .weights {
                let slot = ["recordDate", "tagCode"].compactMap { row[$0] }
                guard unique.insert(slot).inserted else { throw BackupV1.Invalid() }
            }
            // UUID case is part of the original spelling, not a distinct primary key.
            let key: String
            if case .text(let primary) = row[keys[0]] { key = primary } else { key = "1" }
            guard ids.insert(key.uppercased()).inserted else { throw BackupV1.Invalid() }
            sorted.append((key, row))
        }
        return sorted.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private func validate(_ row: BackupV1.Record, keys: [String]) throws {
        guard row.count == keys.count else { throw BackupV1.Invalid() }
        for key in keys {
            guard let value = row[key], accepts(value, for: key) else { throw BackupV1.Invalid() }
        }
        if self == .entries, row["name"] == .null, row["kcal"] == .null { throw BackupV1.Invalid() }
    }

    private func accepts(_ value: BackupValue, for key: String) -> Bool {
        switch value {
        case .null:
            (key == "name" && self == .entries) || ["kcal", "portion", "categoryCode", "note", "defaultKcal",
                "defaultPortion", "workoutNote", "sleepQuality", "targetKcal", "targetOverrideKcal"].contains(key)
        case .integer(let number): accepts(number, for: key)
        case .text(let text): accepts(text, for: key)
        }
    }

    private func accepts(_ number: Int64, for key: String) -> Bool {
        switch key {
        case "id": self == .preferences && number == 1
        case "createdAt", "updatedAt": true
        case "kcal", "defaultKcal": number >= 0
        case "weightG": number > 0 && number.isMultiple(of: 10)
        case "addedOrder", "targetOverrideKcal", "targetKcal", "thresholdDeltaKcal": number > 0
        case "sleepQuality": (1...5).contains(number)
        default: false
        }
    }

    private func accepts(_ text: String, for key: String) -> Bool {
        switch key {
        case "id": self != .preferences && text.utf8.count == 36 && UUID(uuidString: text) != nil
        case "recordDate", "effectiveDate": validDate(text)
        case "name", "defaultPortion": FoodDraft.nonBlank(text) != nil
        case "note", "portion", "workoutNote": true
        case "categoryCode": FoodCategory(rawValue: text) != nil
        case "tagCode", "defaultWeightTag", "statsWeightTag": WeightTag(rawValue: text) != nil
        case "calorieStatsMode": StatsMode(rawValue: text) != nil
        default: false
        }
    }

    private func validDate(_ text: String) -> Bool {
        guard let day = try? Day(text) else { return false }
        // Foundation applies Julian leap years before 1582. SQLite uses Gregorian century rules.
        if day.month == 2, day.day == 29, day.year.isMultiple(of: 100) { return day.year.isMultiple(of: 400) }
        return true
    }
}
