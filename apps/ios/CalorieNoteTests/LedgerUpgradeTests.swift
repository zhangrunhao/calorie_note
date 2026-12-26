import Foundation
import GRDB
import Testing

struct LedgerUpgradeTests {
    private let file = TestDatabase()
    private var directory: URL { StoreLocation.upgradeDirectory(for: file.url) }
    private var before: URL { directory.appending(path: "before.sqlite") }

    private func legacy(_ version: String = "v4") throws -> DatabaseQueue {
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(queue, upTo: version)
        try queue.writeWithoutTransaction { database in
            #expect(try String.fetchOne(database, sql: "PRAGMA journal_mode=WAL") == "wal")
            try database.execute(sql: "PRAGMA wal_autocheckpoint=0")
        }
        try queue.write(BackupFixture.seedLegacy)
        return queue
    }

    private func checkOrigin(_ version: String) throws {
        var config = Configuration()
        config.readonly = true
        let origin = try DatabaseQueue(path: before.path, configuration: config)
        let live = try DatabaseQueue(path: file.url.path)
        try UpgradeCopy.verify(live, against: origin)
        try origin.read { database throws in
            #expect(try Migrations.make().appliedMigrations(database).last == version)
            let night = "SELECT weight_g FROM weight_entries WHERE tag_code='night' ORDER BY weight_g"
            #expect(try Int.fetchAll(database, sql: night) == [62230, 77770])
            let modes = "SELECT calorie_stats_mode FROM daily_details ORDER BY record_date"
            #expect(try String.fetchAll(database, sql: modes) == ["auto", "include", "exclude"])
        }
    }

    @Test func onlyPendingLedgerIsProtected() async throws {
        let target = file.url.deletingLastPathComponent().appending(path: "fixture.json")
        try await checkFreshAndTrial()
        try await checkUpgradeAndRestore(target)
    }

    private func checkFreshAndTrial() async throws {
        let fresh = TestDatabase()
        let target = fresh.url.deletingLastPathComponent().appending(path: "fixture.json")
        try fresh.open().close()
        let current = try fresh.open()
        try BackupFixture.data().write(to: target)
        _ = try await RestoreService(queue: current).prepare(.file(target))
        #expect(!FileManager.default.fileExists(atPath: StoreLocation.upgradeDirectory(for: fresh.url).path))
    }

    private func checkUpgradeAndRestore(_ target: URL) async throws {
        let live = try legacy()
        let copies = SafetyCopy(ledger: file.url)
        let id = UUID()
        let fixture = try LedgerBackup.decode(BackupFixture.data())
        try copies.create(fixture, id: id)
        let safety = try copies.data(for: id.uuidString)
        try await live.write { try SafetyCopy.reference(id, in: $0) }
        let origin = try DatabaseQueue()
        try live.backup(to: origin)
        try live.close()
        let upgraded = try file.open()
        let original = try Data(contentsOf: before)
        var config = Configuration()
        config.readonly = true
        try UpgradeCopy.verify(DatabaseQueue(path: before.path, configuration: config), against: origin)
        #expect(try await BackupCodec.snapshot(upgraded).sameLedger(as: fixture))
        try await upgraded.write { try $0.execute(sql: "UPDATE daily_details SET calorie_stats_mode='exclude'") }
        try upgraded.close()
        let queue = try file.open()
        let service = RestoreService(queue: queue)
        let edited = try await BackupCodec.snapshot(queue)
        #expect(edited.tables[.details]?.map { $0["calorieStatsMode"] } == Array(repeating: .text("exclude"), count: 3))
        #expect(await service.available() == fixture)
        try await checkRejectedFiles(target, queue: queue, ledger: edited, id: id)
        try BackupFixture.data().write(to: target)
        let preview = try await service.prepare(.file(target))
        #expect(try copies.data(for: id.uuidString) == safety)
        try await service.replace(with: preview)
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: fixture))
        #expect(try Data(contentsOf: before) == original)
        let rollback = try await service.prepare(.safety)
        #expect(rollback.reference != id.uuidString && rollback.target.sameLedger(as: edited))
        try await service.replace(with: rollback)
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: edited))
        #expect(try await queue.read(SafetyCopy.reference) != rollback.reference)
        #expect(await service.available()?.sameLedger(as: fixture) == true)
        #expect(try Data(contentsOf: before) == original)
    }

    private func checkRejectedFiles(_ target: URL, queue: DatabaseQueue, ledger: LedgerBackup, id: UUID) async throws {
        let service = RestoreService(queue: queue)
        let safety = try service.copies.data(for: id.uuidString)
        let original = try Data(contentsOf: before)
        let inputs: [(String, RestoreFailure)] = [
            (#"{"type":"calorie-note.backup","version":4,"new":1.5}"#, .newerVersion),
            (#"{"type":"calorie-note.review","version":4}"#, .invalid),
            (#"{"type":"calorie-note.backup","version":"4"}"#, .invalid),
            (#"{"type":"calorie-note.backup","version":4"#, .invalid),
            (#"{"type":"calorie-note.backup","version":4}"#, .selection)
        ]
        for (text, failure) in inputs {
            let bytes = Data(text.utf8)
            try bytes.write(to: target)
            if failure == .selection {
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: target.path)
                #expect(throws: Error.self) { try Data(contentsOf: target) }
            }
            await #expect(throws: failure) { try await service.prepare(.file(target)) }
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            #expect(try Data(contentsOf: target) == bytes)
            #expect(try await BackupCodec.snapshot(queue).sameLedger(as: ledger))
            #expect(try await queue.read(SafetyCopy.reference) == id.uuidString)
            #expect(try service.copies.data(for: id.uuidString) == safety)
            #expect(try Data(contentsOf: before) == original)
        }
    }

    @Test func failureAfterFirstMigrationKeepsOrigin() throws {
        let queue = try legacy("v2")
        var calls = 0
        var upgrade = LedgerUpgrade(preserve: { _ in throw CocoaError(.fileWriteOutOfSpace) }, migrate: { work in
            calls += 1
            try Migrations.make().migrate(work, upTo: "v3")
            throw CocoaError(.fileWriteUnknown)
        })
        #expect(throws: UpgradeFailure.backup) { try upgrade.run(on: queue, at: file.url) }
        #expect(calls == 0)
        upgrade.preserve = nil
        let retry = try DatabaseQueue(path: file.url.path)
        #expect(throws: UpgradeFailure.migration) { try upgrade.run(on: retry, at: file.url) }
        #expect(calls == 1)
        try checkOrigin("v2")
        let original = try Data(contentsOf: before)
        #expect(try file.open().read(LedgerSchema.state) == .current)
        #expect(try Data(contentsOf: before) == original)
    }

    @Test func changedReferenceStopsPublication() throws {
        let live = try legacy()
        try live.write { try SafetyCopy.reference(UUID(), in: $0) }
        let upgrade = LedgerUpgrade(migrate: { work in
            try Migrations.make().migrate(work)
            try work.write { try SafetyCopy.reference(UUID(), in: $0) }
        }, publish: { _, _ in Issue.record("Wrong reference published") })
        #expect(throws: UpgradeFailure.migration) { try upgrade.run(on: live, at: file.url) }
        try checkOrigin("v4")
    }

    @Test func untaggedWeightsKeepSpecificReason() throws {
        let live = try legacy("v1")
        try live.write(BackupFixture.addDailyWeight)
        try live.close()
        #expect(throws: Migrations.Failure.untaggedWeights) { try file.open() }
        try checkOrigin("v1")
    }
}

extension LedgerUpgradeTests {
    private var publishing: URL { directory.appending(path: "publishing.sqlite") }

    @Test(arguments: [false, true])
    func currentVersionAloneDoesNotProvePublication(changeReference: Bool) throws {
        let live = try legacy()
        let copies = SafetyCopy(ledger: file.url)
        let id = UUID()
        try copies.create(LedgerBackup.decode(BackupFixture.data()), id: id)
        let safety = try copies.data(for: id.uuidString)
        try live.write { try SafetyCopy.reference(id, in: $0) }
        let upgrade = LedgerUpgrade(publish: { work, destination in
            try work.backup(to: destination)
            try destination.write {
                if changeReference {
                    try SafetyCopy.reference(UUID(), in: $0)
                } else {
                    try $0.execute(sql: "UPDATE food_entries SET note='changed'")
                }
            }
            throw CocoaError(.fileWriteUnknown)
        })
        #expect(throws: UpgradeFailure.migration) { try upgrade.run(on: live, at: file.url) }
        let original = try Data(contentsOf: before)
        for _ in 0..<2 {
            #expect(throws: UpgradeFailure.migration) { try file.open().close() }
            #expect(try LedgerUpgrade.hasPendingPublication(at: file.url))
            #expect(try Data(contentsOf: before) == original)
            #expect(try copies.data(for: id.uuidString) == safety)
        }
    }

    private func interruptedPublication(committed: Bool) throws {
        let live = try legacy()
        _ = try UpgradeCopy(ledger: file.url).preserve(live)
        let work = try DatabaseQueue()
        try live.backup(to: work)
        try Migrations.make().migrate(work)
        try work.write { try $0.execute(sql: "UPDATE food_entries SET note='verified'") }
        try UpgradeCopy.writeCandidate(work, to: publishing)
        if committed { try work.backup(to: live) }
        try live.close()
    }

    @Test(arguments: [false, true])
    func restartChecksPendingPublication(committed: Bool) throws {
        try interruptedPublication(committed: committed)
        let original = try Data(contentsOf: before)
        let reopened = try file.open()
        #expect(try reopened.read(LedgerSchema.state) == .current)
        #expect(!FileManager.default.fileExists(atPath: publishing.path))
        #expect(try Data(contentsOf: before) == original)
        if committed {
            let sql = "SELECT DISTINCT note FROM food_entries"
            #expect(try reopened.read { try String.fetchAll($0, sql: sql) } == ["verified"])
        } else {
            // A structurally valid work file is not a commit. Recompute from the verified original.
            let ledger = try reopened.read { try BackupCodec.capture($0, createdAt: 0) }
            #expect(try ledger.sameLedger(as: LedgerBackup.decode(BackupFixture.data())))
        }
    }

    @Test func unreadableWorkBlocksCommittedLedger() throws {
        try interruptedPublication(committed: true)
        let original = try Data(contentsOf: before)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: publishing.path)
        #expect(throws: UpgradeFailure.migration) { try file.open().close() }
        #expect(try LedgerUpgrade.hasPendingPublication(at: file.url))
        #expect(try Data(contentsOf: before) == original)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: publishing.path)
        try file.open().close()
        #expect(try !LedgerUpgrade.hasPendingPublication(at: file.url))
    }

    @Test func changedOldLedgerCannotReplaceOrigin() throws {
        try interruptedPublication(committed: false)
        let original = try Data(contentsOf: before)
        let live = try DatabaseQueue(path: file.url.path)
        try live.write { try $0.execute(sql: "UPDATE food_entries SET note='changed'") }
        try live.close()
        #expect(throws: UpgradeFailure.migration) { try file.open().close() }
        #expect(try LedgerUpgrade.hasPendingPublication(at: file.url))
        #expect(try Data(contentsOf: before) == original)
    }

    @Test func pendingProbeRejectsUnexpectedFileType() throws {
        #expect(try !LedgerUpgrade.hasPendingPublication(at: file.url))
        try FileManager.default.createDirectory(at: publishing, withIntermediateDirectories: true)
        #expect(throws: UpgradeFailure.migration) { try LedgerUpgrade.hasPendingPublication(at: file.url) }
        #expect(throws: UpgradeFailure.migration) { try file.open().close() }
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test func pendingPublicationCannotCreateMissingLedger() throws {
        try interruptedPublication(committed: false)
        try FileManager.default.removeItem(at: file.url)
        #expect(throws: UpgradeFailure.migration) { try file.open().close() }
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        #expect(FileManager.default.fileExists(atPath: publishing.path))
    }

    @Test(arguments: [false, true])
    func publicationIsAllOrNothing(committed: Bool) throws {
        let live = try legacy()
        var published = 0
        let upgrade = LedgerUpgrade(publish: { work, destination in
            published += 1
            #expect(try LedgerUpgrade.hasPendingPublication(at: file.url))
            #expect(work.configuration.readonly)
            #expect(try publishing.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
            #expect(!FileManager.default.fileExists(atPath: publishing.path + "-wal"))
            try work.backup(to: destination, pagesPerStep: 1) { progress in
                if !committed && !progress.isCompleted { throw CocoaError(.fileWriteUnknown) }
            }
            #expect(committed)
            throw CocoaError(.fileWriteUnknown)
        })
        if committed {
            let result = try upgrade.run(on: live, at: file.url)
            #expect(try result.read(LedgerSchema.state) == .current)
            try result.close()
        } else {
            #expect(throws: UpgradeFailure.migration) { try upgrade.run(on: live, at: file.url) }
            try checkOrigin("v4")
        }
        #expect(published == 1)
        let original = try Data(contentsOf: before)
        var config = Configuration()
        config.readonly = true
        let copy = try DatabaseQueue(path: before.path, configuration: config)
        #expect(try copy.read(Migrations.make().appliedMigrations).last == "v4")
        try copy.close()
        let abandoned = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: abandoned, withIntermediateDirectories: false)
        let discarded = try DatabaseQueue(path: abandoned.appending(path: "work.sqlite").path)
        try Migrations.make().migrate(discarded)
        try discarded.close()
        let reopened = try file.open()
        #expect(!FileManager.default.fileExists(atPath: abandoned.path))
        #expect(try reopened.read(LedgerSchema.state) == .current)
        let result = try reopened.read { try BackupCodec.capture($0, createdAt: 0) }
        #expect(try result.sameLedger(as: LedgerBackup.decode(BackupFixture.data())))
        #expect(try Data(contentsOf: before) == original)
    }
}
