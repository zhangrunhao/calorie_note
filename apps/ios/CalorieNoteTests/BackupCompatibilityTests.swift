import Foundation
import GRDB
import Testing

struct BackupCompatibilityTests {
    private typealias Object = [String: Any]

    private func fixture() throws -> Object {
        try #require(JSONSerialization.jsonObject(with: BackupFixture.data()) as? Object)
    }

    @Test(arguments: [1, 2])
    func upgradeAndImportProduceSameLedger(version: Int) throws {
        let file = TestDatabase()
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(queue, upTo: version == 1 ? "v3" : "v4")
        try queue.write { database in
            try BackupFixture.seedLegacy(database)
            guard version == 2 else { return }
            try BackupFixture.addDailyWeight(database)
            try database.execute(sql: """
                INSERT INTO weight_entries VALUES
                  ('C0000000-0000-4000-8000-000000000004','2026-12-09',61000,'night',9,10,NULL),
                  ('C0000000-0000-4000-8000-000000000005','2026-12-10',62000,'morning',10,11,NULL)
                """)
        }
        try queue.close()
        let upgraded = try file.open().read { try BackupCodec.capture($0, createdAt: 0) }
        var root = try fixture()
        if version == 2 {
            root["version"] = 2
            var weights = try #require(root["weights"] as? [Object])
            weights.append(contentsOf: [
                ["id": "C0000000-0000-4000-8000-000000000003", "recordDate": "2026-12-08",
                 "weightG": 65350, "tagCode": NSNull(), "createdAt": 8, "updatedAt": 9],
                ["id": "C0000000-0000-4000-8000-000000000004", "recordDate": "2026-12-09",
                 "weightG": 61000, "tagCode": "night", "createdAt": 9, "updatedAt": 10],
                ["id": "C0000000-0000-4000-8000-000000000005", "recordDate": "2026-12-10",
                 "weightG": 62000, "tagCode": "morning", "createdAt": 10, "updatedAt": 11]
            ])
            root["weights"] = weights
        }
        let imported = try LedgerBackup.decode(JSONSerialization.data(withJSONObject: root))
        #expect(upgraded.summary.weights == (version == 1 ? 1 : 3))
        #expect(upgraded.sameLedger(as: imported))
    }

    @Test func legacyRoundTrip() throws {
        let first = try LedgerBackup.decodeSource(BackupFixture.data())
        #expect(first.version == .version1 && first.ledger.summary.weights == 1)
        var root = try fixture()
        root["version"] = 2
        var weights = try #require(root["weights"] as? [Object])
        var daily = try #require(weights.first)
        daily["id"] = UUID().uuidString.lowercased()
        daily["recordDate"] = "2026-12-08"
        daily["tagCode"] = NSNull()
        weights.append(daily)
        root["weights"] = weights
        let source = try LedgerBackup.decodeSource(JSONSerialization.data(withJSONObject: root))
        #expect(source.version == .version2 && source.ledger.summary.weights == 2)
        var expected = first.ledger.tables
        expected[.weights]?.append(try daily.mapValues(BackupValue.init(json:)))
        #expect(try LedgerBackup(createdAt: first.ledger.createdAt, tables: expected) == source.ledger)
        let details = try #require(source.ledger.tables[.details])
        #expect(details.map { $0["calorieStatsMode"] } == Array(repeating: .text("auto"), count: 3))
        #expect(source.ledger.tables[.preferences]?.first?["defaultWeightTag"] == .text("night"))
        let next = try LedgerBackup.decodeSource(source.ledger.encoded())
        #expect(next.version == .version3 && next.ledger == source.ledger)
    }

    @Test(arguments: [1, 2])
    func invalidBeforeFiltering(_ version: Int) throws {
        var root = try fixture()
        root["version"] = version
        let weights = try #require(root["weights"] as? [Object])
        let night = try #require(weights.last)
        var duplicate = night
        duplicate["id"] = UUID().uuidString
        var invalid = night
        invalid["weightG"] = 0
        var missing = night
        missing.removeValue(forKey: "tagCode")
        for rows in [[night, duplicate], [invalid], [missing]] {
            root["weights"] = rows
            let data = try JSONSerialization.data(withJSONObject: root)
            #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(data) }
        }
        root["weights"] = weights
        var details = try #require(root["details"] as? [Object])
        details[0]["calorieStatsMode"] = "unknown"
        root["details"] = details
        let data = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(data) }
    }

    @Test func futureHeaderIsNotSchemaValidation() {
        for json in [
            #"{"type":"calorie-note.backup","version":4,"new":{"value":1.5}}"#,
            #"{"new":[{"version":3},"\",}",true],"ver\u0073ion" : 12 ,"type":"calorie-note.backup"}"#
        ] {
            let data = Data(json.utf8)
            #expect(throws: LedgerBackup.TooNew.self) { try LedgerBackup.decodeSource(data) }
        }
    }

    @Test func ambiguousHeaderIsInvalid() {
        let prefix = #"{"type":"calorie-note.backup","version":"#
        let invalid = [#""4""#, "4.0", "4e0", "true", "0", "-4", "9223372036854775808",
                       #"4,"type":"calorie-note.backup""#, #"4,"ver\u0073ion":4"#,
                       #"4,"new":1,"new":2"#, "4,", #"4,"new":[1, ]"#, #"4,"new":{"v":1,}"#]
        for json in invalid.map({ prefix + $0 + "}" }) + [
            prefix + "4", #"{"type":"calorie-note.review","version":4}"#,
            #"{"version":4}"#, #"{"type":"calorie-note.backup","new":{"version":4}}"#
        ] {
            #expect(throws: LedgerBackup.Invalid.self, "invalid: \(json)") {
                try LedgerBackup.decodeSource(Data(json.utf8))
            }
        }
    }

    @Test func currentFormatRejectsLegacyValues() throws {
        var root = try fixture()
        root["version"] = 3
        let weights = try #require(root["weights"] as? [Object])
        root["weights"] = [weights[0]]
        let included = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(included) }
        var details = try #require(root["details"] as? [Object])
        details[1]["calorieStatsMode"] = "auto"
        root["details"] = details
        let ledger = try LedgerBackup.decode(JSONSerialization.data(withJSONObject: root))
        #expect(ledger.tables[.details]?.last?["calorieStatsMode"] == .text("exclude"))
        #expect(try LedgerBackup.decode(ledger.encoded()) == ledger)
        root["version"] = 4
        let unknown = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: LedgerBackup.TooNew.self) { try LedgerBackup.decode(unknown) }
        root["version"] = 3
        root["weights"] = [weights[1]]
        let night = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: LedgerBackup.Invalid.self) { try LedgerBackup.decode(night) }
    }

    @Test func onlyNightPreviewsAndInstallsEmptyLedger() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        try await queue.write(BackupFixture.seed)
        var root = try fixture()
        root["version"] = 2
        for key in ["entries", "templates", "details", "rules"] { root[key] = [Object]() }
        let weights = try #require(root["weights"] as? [Object])
        root["weights"] = [weights[1]]
        let data = try JSONSerialization.data(withJSONObject: root)
        let url = file.url.deletingLastPathComponent().appending(path: "night.json")
        try data.write(to: url)
        let service = RestoreService(queue: queue)
        let preview = try await service.prepare(.file(url))
        #expect(preview.sourceVersion == .version2 && preview.target.summary.isEmpty)
        try await service.replace(with: preview)
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: preview.target))
        #expect(try Data(contentsOf: url) == data)
    }
}
