import Foundation
import GRDB
import Testing

private final class FixtureBundle {}

enum BackupFixture {
    static func data() throws -> Data {
        let resource = Bundle(for: FixtureBundle.self).url(forResource: "backup-v1", withExtension: "json")
        return try Data(contentsOf: #require(resource))
    }

    static func invalidDay() throws -> Data {
        // A non-leap century can pass Foundation's Julian calendar but not SQLite's Gregorian check.
        let valid = try #require(String(data: data(), encoding: .utf8))
        return Data(valid.replacingOccurrences(of: "2026-12-07", with: "1500-02-29").utf8)
    }

    static func addDailyWeight(_ database: Database) throws {
        try database.execute(sql: """
            INSERT INTO weight_entries VALUES
            ('C0000000-0000-4000-8000-000000000003','2026-12-08',65350,NULL,8,9,NULL)
            """)
    }

    static func seedLegacy(_ database: Database) throws {
        try seed(database)
        try database.execute(sql: """
            INSERT INTO weight_entries VALUES
              ('C0000000-0000-4000-8000-000000000002','2026-12-07',62230,'night',5,5,NULL),
              ('D0000000-0000-4000-8000-000000000003','2026-12-07',77770,'night',5,5,6);
            UPDATE daily_details SET calorie_stats_mode='include' WHERE record_date='2026-12-08';
            UPDATE daily_details SET calorie_stats_mode='exclude' WHERE record_date='2026-12-09';
            """)
    }

    static func seed(_ database: Database) throws {
        try database.execute(sql: """
            INSERT INTO food_entries VALUES
              ('A0000000-0000-4000-8000-000000000001','2026-12-07',' 测试餐 ',600,'半份','meal','留白  ',10,11,NULL),
              ('A0000000-0000-4000-8000-000000000002','2026-12-07',' 测试餐 ',600,'半份','meal',NULL,12,12,NULL),
              ('A0000000-0000-4000-8000-000000000003','2026-12-07','未知',NULL,NULL,NULL,NULL,13,13,NULL),
              ('A0000000-0000-4000-8000-000000000004','2026-12-08',NULL,0,NULL,NULL,NULL,14,14,NULL),
              ('D0000000-0000-4000-8000-000000000001','2020-01-02','已删',88,NULL,NULL,NULL,1,1,2);
            INSERT INTO food_templates VALUES
              ('B0000000-0000-4000-8000-000000000001','Café',NULL,NULL,'drink',5,1,7,NULL),
              ('B0000000-0000-4000-8000-000000000002','Cafe\u{301}',NULL,NULL,'drink',2,2,2,NULL),
              ('D0000000-0000-4000-8000-000000000002','已删',NULL,0,NULL,3,1,1,2);
            INSERT INTO weight_entries VALUES
              ('C0000000-0000-4000-8000-000000000001','2026-12-07',61230,'morning',3,4,NULL);
            INSERT INTO daily_details VALUES
              ('2026-12-07',4,'散步','示例',1000,'auto',20,21),
              ('2026-12-08',NULL,NULL,NULL,NULL,'auto',22,22),
              ('2026-12-09',NULL,NULL,NULL,NULL,'auto',23,23);
            INSERT INTO calorie_rules VALUES
              ('2026-12-01',1800,200,6,6),('2026-12-08',NULL,300,8,8),('2026-12-09',1900,400,9,9);
            UPDATE preferences SET default_weight_tag='night',stats_weight_tag='morning',created_at=1,updated_at=22;
            """)
    }
}

struct BackupTests {
    private let source = TestDatabase()
    private let target = TestDatabase()
    private typealias Object = [String: Any]

    @Test func untaggedRoundTrip() async throws {
        let queue = try source.open()
        try await queue.write(BackupFixture.seed)
        try await queue.write(BackupFixture.addDailyWeight)
        let file = try await BackupCodec.snapshot(queue)
        var json = try #require(JSONSerialization.jsonObject(with: file.encoded()) as? Object)
        #expect(json["version"] as? Int == 3)
        let weights = try #require(json["weights"] as? [Object])
        let row = try #require(weights.first { $0["recordDate"] as? String == "2026-12-08" })
        #expect(row["tagCode"] is NSNull && row["weightG"] as? Int == 65350)
        let data = try file.encoded()
        #expect(try LedgerBackup.decode(data) == file)
        json["version"] = 1
        let wrongVersion = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(wrongVersion) }
        json["version"] = 2
        for tag: Any in [NSNull(), "morning", "night", "other"] as [Any] {
            var extra = row
            extra["id"] = UUID().uuidString
            extra["tagCode"] = tag
            for order in [weights + [extra], [extra] + weights] {
                json["weights"] = order
                let invalid = try JSONSerialization.data(withJSONObject: json)
                #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(invalid) }
            }
        }
    }

    @Test func backupRoundTrip() async throws {
        let queue = try source.open()
        try await queue.write(BackupFixture.seed)
        let file = try await queue.read { try BackupCodec.capture($0, createdAt: 1_797_595_200_000) }
        let data = try file.encoded()
        let expected = try BackupFixture.data()
        let json = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(json["version"] as? Int == 3)
        #expect(try LedgerBackup.decode(expected) == file)
        let entries = try #require(json["entries"] as? [Object])
        #expect(entries.contains { $0["kcal"] is NSNull })
        #expect(entries.contains { $0["name"] is NSNull && $0["kcal"] as? Int == 0 })
        let text = try #require(String(data: data, encoding: .utf8))
        for excluded in ["已删", "D0000000-", "deletedAt", "77770", "grdb_", "demo", "safety"] {
            #expect(!text.contains(excluded))
        }
        let decoded = try LedgerBackup.decode(expected)
        #expect(try LedgerBackup.decode(data) == decoded)
        let second = try target.open()
        try await second.write { database in
            try BackupCodec.clear(database)
            try BackupCodec.insert(decoded, into: database)
        }
        try second.close()
        let reopened = try target.open()
        let copy = try await reopened.read { try BackupCodec.capture($0, createdAt: 50) }
        #expect(copy.sameLedger(as: file))
        #expect(copy.createdAt != file.createdAt)
        try await verifyRestored(reopened)
    }

    private func verifyRestored(_ queue: DatabaseQueue) async throws {
        let query = ReuseQuery(queue: queue)
        #expect(try await query.search("测试餐").history.count == 1)
        let templates = try await query.search("").templates
        #expect(templates.map(\.addedOrder) == [2, 5])
        #expect(templates.map { Data($0.spec.name.utf8) } == [Data("Cafe\u{301}".utf8), Data("Café".utf8)])
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2026-12-18")
        let range = try Day("2026-12-07")...Day("2026-12-13")
        let week = try await days.summaries(in: range, today: today).map(\.summary)
        #expect(week[0].level == .red && week[0].unknown == 1)
        #expect(week[0].target == 1000 && week[0].delta == 200 && week[0].balance == -200)
        #expect(week[1].known == 0 && week[1].unknown == 0 && week[1].balance == nil)
        #expect(week[1].target == nil && week[2].target == 1900 && week[2].mode == .auto)
        #expect(CalorieEngine.average(week).value == 1200)
        let weights = try await queue.read { try WeightRepository.entries(on: Day("2026-12-07"), db: $0) }
        #expect(weights.map(\.grams) == [61230])
    }

    @Test func requireUTF8AndGregorianDay() async throws {
        let queue = try source.open()
        let data = try await BackupCodec.snapshot(queue).encoded()
        let text = try #require(String(data: data, encoding: .utf8))
        let utf16 = try #require(text.data(using: .utf16LittleEndian))
        #expect(throws: (any Error).self) { try LedgerBackup.decode(utf16) }
        let invalid = try BackupFixture.invalidDay()
        #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(invalid) }
    }

    @Test func rejectInvalidBackup() throws {
        let data = try BackupFixture.data()
        _ = try LedgerBackup.decode(data)
        let text = try #require(String(data: data, encoding: .utf8))
        let invalid = [
            ("calorie-note.backup", "calorie-note.review"), ("calorie-note.backup", "calorie-note.demo.backup"),
            ("\"version\": 1", "\"version\": 4"), ("\"version\": 1", "\"version\": true"),
            ("\"version\": 1", "\"version\": 1.0"), ("\"version\": 1", "\"version\":1,\"version\":1"),
            ("\"entries\":", "\"demo\":true,\"entries\":"), ("\"note\":null,", ""),
            ("\"note\":null", "\"note\":null,\"deletedAt\":null"), ("1797595200000", "9223372036854775808"),
            ("\"kcal\":600", "\"kcal\":-1"), ("\"kcal\":0", "\"kcal\":null"), ("\"kcal\":0", "\"kcal\":false"),
            ("\"kcal\":600", "\"kcal\":600.5"), ("2026-12-07", "2026-02-29"), ("\"meal\"", "\"正餐\""),
            ("A0000000-", "bad-"), ("A0000000-0000-4000-8000-000000000002", "a0000000-0000-4000-8000-000000000001"),
            ("Cafe\\u0301", "Caf\\u00e9"), ("\"addedOrder\":2", "\"addedOrder\":5"), ("\"Café\"", "\"  \""),
            ("61230", "61231"), ("61230", "0"), ("\"tagCode\":\"night\"", "\"tagCode\":null"),
            ("\"night\"", "\"morning\""), ("\"sleepQuality\":4", "\"sleepQuality\":6"), ("include", "other"),
            ("2026-12-01", "2026-12-09"), ("1800", "0"), ("\"thresholdDeltaKcal\":200", "\"thresholdDeltaKcal\":0"),
            ("\"id\":1", "\"id\":0"), ("\"preferences\":", "\"preferences\":[],\"other\":"),
            ("\"statsWeightTag\":\"morning\"", "\"statsWeightTag\":\"day\"")
        ]
        for (key, replacement) in invalid {
            let modified = text.replacingOccurrences(of: key, with: replacement)
            #expect(throws: (any Error).self, "invalid: \(key) → \(replacement)") {
                try LedgerBackup.decode(Data(modified.utf8))
            }
        }
        #expect(throws: (any Error).self) { try LedgerBackup.decode(data.dropLast(8)) }
        var object = try #require(JSONSerialization.jsonObject(with: data) as? Object)
        object["preferences"] = [object["preferences"]]
        #expect(throws: (any Error).self) { try LedgerBackup.decode(JSONSerialization.data(withJSONObject: object)) }
    }
}
