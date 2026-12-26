import Foundation
import GRDB

enum UpgradeFailure: Error, Equatable { case backup, migration }

struct LedgerUpgrade {
    var preserve: ((DatabaseQueue) throws -> URL)?
    var migrate: (DatabaseQueue) throws -> Void = { try Migrations.make().migrate($0) }
    var publish: (DatabaseQueue, DatabaseQueue) throws -> Void = { try $0.backup(to: $1) }

    // Only called during exclusive startup, before any candidate or work queue exists.
    static func cleanInterrupted(at url: URL) {
        let directory = StoreLocation.upgradeDirectory(for: url)
        let manager = FileManager.default
        guard let children = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for child in children {
            let name = child.lastPathComponent
            guard UUID(uuidString: name)?.uuidString == name,
                  (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            try? manager.removeItem(at: child)
        }
    }

    private static func publication(at url: URL) -> URL {
        StoreLocation.upgradeDirectory(for: url).appending(path: "publishing.sqlite")
    }

    private static func regularFileExists(at url: URL) throws -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw UpgradeFailure.migration
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw UpgradeFailure.migration }
        return true
    }

    static func hasPendingPublication(at url: URL) throws -> Bool {
        try regularFileExists(at: publication(at: url))
    }

    private static func existingLedger(at url: URL) throws -> DatabaseQueue {
        guard try regularFileExists(at: url) else { throw UpgradeFailure.migration }
        return try DatabaseQueue(path: url.path)
    }

    func resume(at url: URL) throws -> DatabaseQueue {
        do {
            let before = StoreLocation.upgradeDirectory(for: url).appending(path: "before.sqlite")
            let origin = try UpgradeCopy.readOnlyCopy(at: before)
            defer { try? origin.close() }
            let live = try Self.existingLedger(at: url)
            switch try live.read(LedgerSchema.state) {
            case .fresh: throw UpgradeFailure.migration
            case .current:
                return try confirm(live, against: origin, at: url)
            case .pending:
                // The old ledger survived. Never publish a work file left by a previous process.
                try origin.read(UpgradeCopy.checkIntegrity)
                try UpgradeCopy.verify(live, against: origin)
                try FileManager.default.removeItem(at: Self.publication(at: url))
                return try migrateAndPublish(from: origin, to: live, at: url)
            }
        } catch Migrations.Failure.untaggedWeights {
            throw Migrations.Failure.untaggedWeights
        } catch { throw UpgradeFailure.migration }
    }

    func run(on live: DatabaseQueue, at url: URL) throws -> DatabaseQueue {
        let origin: DatabaseQueue
        do {
            let path = try (preserve ?? UpgradeCopy(ledger: url).preserve)(live)
            origin = try UpgradeCopy.readOnlyCopy(at: path)
        } catch { throw UpgradeFailure.backup }
        defer { try? origin.close() }
        return try migrateAndPublish(from: origin, to: live, at: url)
    }

    private func migrateAndPublish(from origin: DatabaseQueue, to live: DatabaseQueue,
                                   at url: URL) throws -> DatabaseQueue {
        do {
            let directory = StoreLocation.upgradeDirectory(for: url)
                .appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: directory) }
            try UpgradeCopy.protect(directory)
            let path = directory.appending(path: "work.sqlite")
            let work = try DatabaseQueue(path: path.path)
            defer { try? work.close() }
            try UpgradeCopy.protect(path)
            try origin.backup(to: work)
            try migrate(work)
            try validate(work, against: origin)
            try work.close()
            try UpgradeCopy.disableWAL(at: path)
            try UpgradeCopy.protect(path)
            try UpgradeCopy.checkStandaloneFile(path)
            // The closed work file is both the durable pending flag and the expected publication.
            guard renamex_np(path.path, Self.publication(at: url).path, UInt32(RENAME_EXCL)) == 0 else {
                throw UpgradeFailure.migration
            }
            let staged = try UpgradeCopy.readOnlyCopy(at: Self.publication(at: url))
            try validate(staged, against: origin)
            try UpgradeCopy.verify(live, against: origin)
            // A lost acknowledgement is not proof of rollback. Verify the reopened file either way.
            try? publish(staged, live)
            try staged.close()
            try live.close()
            return try confirm(Self.existingLedger(at: url), against: origin, at: url)
        } catch Migrations.Failure.untaggedWeights {
            throw Migrations.Failure.untaggedWeights
        } catch { throw UpgradeFailure.migration }
    }

    private func validate(_ work: DatabaseQueue, against origin: DatabaseQueue) throws {
        let reference = try origin.read { database -> String? in
            guard try Migrations.make().appliedIdentifiers(database).contains("v3") else { return nil }
            return try SafetyCopy.reference(database)
        }
        try work.read { database in
            try UpgradeCopy.checkIntegrity(database)
            guard try LedgerSchema.state(database) == .current,
                  try SafetyCopy.reference(database) == reference else { throw UpgradeFailure.migration }
        }
    }

    private func confirm(_ result: DatabaseQueue, against origin: DatabaseQueue, at url: URL) throws -> DatabaseQueue {
        let path = Self.publication(at: url)
        try origin.read { database in
            try UpgradeCopy.checkIntegrity(database)
            guard try LedgerSchema.state(database) == .pending else { throw UpgradeFailure.migration }
        }
        if try result.read(LedgerSchema.state) == .pending {
            try UpgradeCopy.verify(result, against: origin)
            try FileManager.default.removeItem(at: path)
            throw UpgradeFailure.migration
        }
        let work = try UpgradeCopy.readOnlyCopy(at: path)
        try validate(work, against: origin)
        try UpgradeCopy.verify(result, against: work)
        try work.close()
        try FileManager.default.removeItem(at: path)
        return result
    }
}
