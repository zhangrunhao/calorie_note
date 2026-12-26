import Foundation
import GRDB

enum LedgerSchema {
    case fresh, pending, current

    static func state(_ database: Database) throws -> LedgerSchema {
        let migrator = Migrations.make()
        let applied = try migrator.appliedIdentifiers(database)
        guard applied == Set(migrator.migrations.prefix(applied.count)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if applied.isEmpty {
            let existing = "SELECT 1 FROM sqlite_schema WHERE tbl_name != 'grdb_migrations' LIMIT 1"
            guard try Int.fetchOne(database, sql: existing) == nil else { throw CocoaError(.fileReadCorruptFile) }
            return .fresh
        }
        return applied.count == migrator.migrations.count ? .current : .pending
    }
}

struct UpgradeCopy {
    let ledger: URL
    var write: (DatabaseQueue, URL) throws -> Void = writeCandidate

    func preserve(_ source: DatabaseQueue) throws -> URL {
        let manager = FileManager.default
        let directory = StoreLocation.upgradeDirectory(for: ledger)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.protect(directory)
        let temporary = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: temporary) }
        try Self.protect(temporary)
        let candidate = temporary.appending(path: "candidate.sqlite")
        try write(source, candidate)
        try Self.protect(candidate)
        try verifyFile(candidate, against: source)
        try Self.checkStandaloneFile(candidate)
        let destination = directory.appending(path: "before.sqlite")
        // Both paths are on the same volume. Never unlink the last good copy first.
        guard rename(candidate.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return destination
    }

    static func checkStandaloneFile(_ candidate: URL) throws {
        let temporary = candidate.deletingLastPathComponent()
        // SQLite can leave an unused shared-memory index after switching out of WAL.
        let files = try FileManager.default.contentsOfDirectory(atPath: temporary.path)
        guard Set(files).isSubset(of: [candidate.lastPathComponent, candidate.lastPathComponent + "-shm"]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    static func protect(_ url: URL) throws {
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        var location = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try location.setResourceValues(values)
        let flags = try location.resourceValues(forKeys: [.isDirectoryKey, .isExcludedFromBackupKey])
        guard flags.isExcludedFromBackup == true else { throw CocoaError(.fileWriteNoPermission) }
        #if !targetEnvironment(simulator)
        if flags.isDirectory != true {
            let protection = try location.resourceValues(forKeys: [.fileProtectionKey]).fileProtection
            guard protection == .complete else { throw CocoaError(.fileWriteNoPermission) }
        }
        #endif
    }

    static func writeCandidate(_ source: DatabaseQueue, to url: URL) throws {
        let candidate = try DatabaseQueue(path: url.path)
        try protect(url)
        try source.backup(to: candidate)
        try candidate.close()
        // Reopen to load the source journal mode copied in the header before switching it off.
        try disableWAL(at: url)
    }

    static func disableWAL(at url: URL) throws {
        let standalone = try DatabaseQueue(path: url.path)
        try standalone.writeWithoutTransaction { database in
            guard try String.fetchOne(database, sql: "PRAGMA journal_mode=DELETE") == "delete" else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        try standalone.close()
    }

    private func verifyFile(_ url: URL, against source: DatabaseQueue) throws {
        let candidate = try Self.readOnlyCopy(at: url)
        try Self.verify(candidate, against: source)
        try candidate.close()
    }

    static func readOnlyCopy(at url: URL) throws -> DatabaseQueue {
        var config = Configuration()
        config.readonly = true
        let candidate = try DatabaseQueue(path: url.path, configuration: config)
        let mode = try candidate.read { try String.fetchOne($0, sql: "PRAGMA journal_mode") }
        guard mode == "delete" else { throw CocoaError(.fileReadCorruptFile) }
        return candidate
    }

    static func checkIntegrity(_ database: Database) throws {
        guard try String.fetchAll(database, sql: "PRAGMA integrity_check") == ["ok"] else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    static func verify(_ candidate: DatabaseQueue, against source: DatabaseQueue) throws {
        try source.read { original in
            try candidate.read { copy in
                try checkIntegrity(copy)
                let tables = try String.fetchAll(original, sql: "SELECT name FROM sqlite_schema WHERE type='table'")
                for table in ["sqlite_schema"] + tables {
                    try compare(table, original, copy)
                }
            }
        }
    }

    private static func compare(_ table: String, _ original: Database, _ copy: Database) throws {
        let name = table.replacingOccurrences(of: "\"", with: "\"\"").quotedDatabaseIdentifier
        let names = try original.makeStatement(sql: "SELECT * FROM main.\(name)").columnNames
        // Swift String equality folds canonically equivalent text. Compare SQLite bytes and types instead.
        let fields = names.map { column in
            let key = column.replacingOccurrences(of: "\"", with: "\"\"").quotedDatabaseIdentifier
            return "typeof(\(key)), CASE typeof(\(key)) WHEN 'text' THEN CAST(\(key) AS BLOB) ELSE \(key) END"
        }
        let sql = "SELECT rowid, \(fields.joined(separator: ",")) FROM main.\(name) ORDER BY rowid"
        let expected = try Row.fetchCursor(original, sql: sql)
        let actual = try Row.fetchCursor(copy, sql: sql)
        while let row = try expected.next() {
            guard try actual.next() == row else { throw CocoaError(.fileReadCorruptFile) }
        }
        guard try actual.next() == nil else { throw CocoaError(.fileReadCorruptFile) }
    }
}
