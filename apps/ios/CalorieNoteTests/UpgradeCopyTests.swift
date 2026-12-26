import Foundation
import GRDB
import Testing

struct UpgradeCopyTests {
    private let file = TestDatabase()

    @Test func classifiesLedgerWithoutWriting() throws {
        let queue = try DatabaseQueue()
        #expect(try queue.read(LedgerSchema.state) == .fresh)
        #expect(try queue.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM sqlite_schema") } == 0)
        try queue.write {
            try $0.execute(sql: "CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)")
        }
        #expect(try queue.read(LedgerSchema.state) == .fresh)
        let migrator = Migrations.make()
        for version in migrator.migrations {
            try migrator.migrate(queue, upTo: version)
            let expected: LedgerSchema = version == "v5" ? .current : .pending
            #expect(try queue.read(LedgerSchema.state) == expected)
            #expect(try queue.read(migrator.appliedMigrations).last == version)
        }
        for sql in ["INSERT INTO grdb_migrations VALUES ('v6')",
                    "DELETE FROM grdb_migrations WHERE identifier IN ('v6','v2')",
                    "DELETE FROM grdb_migrations", "DROP TABLE grdb_migrations"] {
            try queue.write { try $0.execute(sql: sql) }
            #expect(throws: Error.self) { try queue.read(LedgerSchema.state) }
        }
    }

    private func legacy() throws -> DatabaseQueue {
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let source = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(source, upTo: "v4")
        return source
    }

    @Test func preservesCommittedWAL() throws {
        let source = try legacy()
        let safety = SafetyCopy(ledger: file.url)
        let id = UUID()
        let backup = try LedgerBackup.decode(BackupFixture.data())
        try safety.create(backup, id: id)
        try source.writeWithoutTransaction { database in
            #expect(try String.fetchOne(database, sql: "PRAGMA journal_mode=WAL") == "wal")
            try database.execute(sql: "PRAGMA wal_autocheckpoint=0")
        }
        let main = try Data(contentsOf: file.url)
        try source.write { database in
            try BackupFixture.seedLegacy(database)
            try BackupFixture.addDailyWeight(database)
            try SafetyCopy.reference(id, in: database)
        }
        #expect(try Data(contentsOf: file.url) == main)
        #expect(FileManager.default.fileExists(atPath: file.url.path + "-wal"))
        let url = try UpgradeCopy(ledger: file.url).preserve(source)
        let directory = StoreLocation.upgradeDirectory(for: file.url)
        #expect(url == directory.appending(path: "before.sqlite"))
        for item in [directory, url] {
            let flags = try item.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(flags.isExcludedFromBackup == true)
        }
        let protection = try url.resourceValues(forKeys: [.fileProtectionKey]).fileProtection
        #if targetEnvironment(simulator)
        #expect(protection == .complete || protection == .completeUntilFirstUserAuthentication)
        #else
        #expect(protection == .complete)
        #endif
        var config = Configuration()
        config.readonly = true
        let copy = try DatabaseQueue(path: url.path, configuration: config)
        #expect(try copy.read { try String.fetchOne($0, sql: "PRAGMA journal_mode") } == "delete")
        #expect(try copy.read(Migrations.make().appliedIdentifiers) == ["v1", "v2", "v3", "v4"])
        #expect(try copy.read(SafetyCopy.reference) == id.uuidString)
        for table in ["sqlite_schema", "grdb_migrations", "food_entries", "food_templates", "weight_entries",
                      "daily_details", "calorie_rules", "preferences", "restore_state"] {
            let sql = "SELECT rowid,* FROM \(table) ORDER BY rowid"
            let original = try source.read { try Row.fetchAll($0, sql: sql) }
            #expect(try copy.read { try Row.fetchAll($0, sql: sql) } == original)
        }
        try copy.close()
        try source.write(safety.clean)
        #expect(try safety.load(id.uuidString) == backup)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["before.sqlite"])
    }

    @Test func failedCandidateKeepsPrevious() throws {
        let source = try legacy()
        try source.write(BackupFixture.seedLegacy)
        let copies = UpgradeCopy(ledger: file.url)
        let previous = try copies.preserve(source)
        let original = try Data(contentsOf: previous)
        try source.write { try $0.execute(sql: "UPDATE food_entries SET note='Café' WHERE deleted_at IS NOT NULL") }
        let failures: [(DatabaseQueue, URL) throws -> Void] = [
            { _, _ in throw CocoaError(.fileWriteOutOfSpace) },
            { _, url in try Data().write(to: url) },
            { queue, url in
                try UpgradeCopy.writeCandidate(queue, to: url)
                let candidate = try DatabaseQueue(path: url.path)
                try candidate.write { database in
                    try database.execute(sql: "UPDATE food_entries SET note='Cafe\u{301}' WHERE deleted_at IS NOT NULL")
                }
                try candidate.close()
            }
        ]
        for failure in failures {
            let broken = UpgradeCopy(ledger: file.url, write: failure)
            #expect(throws: Error.self) { try broken.preserve(source) }
            #expect(try Data(contentsOf: previous) == original)
            let directory = previous.deletingLastPathComponent()
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["before.sqlite"])
        }
        #expect(try copies.preserve(source) == previous)
        #expect(try Data(contentsOf: previous) != original)
    }
}
