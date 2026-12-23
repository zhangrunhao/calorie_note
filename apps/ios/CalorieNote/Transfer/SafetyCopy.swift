import Foundation
import GRDB

/// A candidate is never the live safety copy until its ID commits with the business rows.
struct SafetyCopy: Sendable {
    let ledger: URL
    var write: @Sendable (Data, URL) throws -> Void = { data, url in
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
    var read: @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }

    private var directory: URL { StoreLocation.safetyDirectory(for: ledger) }

    func url(for id: UUID) -> URL {
        directory.appending(path: id.uuidString, directoryHint: .isDirectory).appending(path: "backup.json")
    }

    func create(_ file: LedgerBackup, id: UUID) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try exclude(directory)
        let destination = url(for: id)
        // Reserving a new directory avoids the race between an existence check and atomic rename.
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: false)
        try write(file.encoded(), destination)
        try manager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
        try exclude(destination)
        #if !targetEnvironment(simulator)
        let flags = try destination.resourceValues(forKeys: [.fileProtectionKey, .isExcludedFromBackupKey])
        guard flags.fileProtection == .complete, flags.isExcludedFromBackup == true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        #endif
        guard try loadCandidate(id) == file else { throw LedgerBackup.Invalid() }
    }

    private func exclude(_ url: URL) throws {
        var location = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try location.setResourceValues(values)
    }

    func data(for reference: String) throws -> Data {
        guard let id = UUID(uuidString: reference), id.uuidString == reference else { throw LedgerBackup.Invalid() }
        return try read(url(for: id))
    }

    func load(_ reference: String) throws -> LedgerBackup {
        try LedgerBackup.decode(data(for: reference))
    }

    func loadCandidate(_ id: UUID) throws -> LedgerBackup {
        let source = try LedgerBackup.decodeSource(data(for: id.uuidString))
        guard source.version == .version3 else { throw LedgerBackup.Invalid() }
        return source.ledger
    }

    static func reference(_ database: Database) throws -> String? {
        guard let row = try Row.fetchOne(database, sql: "SELECT file_id FROM restore_state WHERE id=1") else {
            throw LedgerBackup.Invalid()
        }
        return row["file_id"]
    }

    static func reference(_ id: UUID, in database: Database) throws {
        try database.execute(sql: "UPDATE restore_state SET file_id=? WHERE id=1", arguments: [id.uuidString])
        guard database.changesCount == 1 else { throw LedgerBackup.Invalid() }
    }

    /// Run on the ledger queue, only after a known commit or a successful open.
    func clean(_ database: Database) throws {
        let current = try Self.reference(database)
        if let current, UUID(uuidString: current)?.uuidString != current { return }
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return }
        for child in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let name = child.lastPathComponent
            guard name != current, UUID(uuidString: name)?.uuidString == name else { continue }
            try manager.removeItem(at: child)
        }
    }
}
