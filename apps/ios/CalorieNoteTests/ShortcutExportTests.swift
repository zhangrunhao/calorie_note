import Foundation
import GRDB
import Testing

@MainActor
struct ShortcutExportTests {
    private let source = TestDatabase()
    private let target = TestDatabase()

    @Test func matchesManualAndRestores() async throws {
        let queue = try source.open()
        try await queue.write { database in
            try BackupFixture.seed(database)
            try database.execute(sql: "UPDATE daily_details SET calorie_stats_mode='exclude' WHERE note IS NOT NULL")
        }
        let writes = LedgerWrites()
        let model = BackupModel(writes: writes) { try await BackupCodec.snapshot(queue) }
        await model.load()
        let manual = await model.beginExport()
        let manualLedger = try LedgerBackup.decode(#require(manual).data)
        model.finish(.saved)
        let access = ShortcutExport()
        access.attach(queue: queue, writes: writes)
        let attachment = try await access.file(at: source.url)
        let decoded = try LedgerBackup.decodeSource(attachment.data)
        #expect(decoded.version == .version3)
        #expect(decoded.ledger.sameLedger(as: manualLedger))
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: manualLedger))

        let destination = try target.open()
        let url = target.url.deletingLastPathComponent().appending(path: attachment.filename)
        try attachment.data.write(to: url)
        let service = RestoreService(queue: destination)
        let preview = try await service.prepare(.file(url))
        try await service.replace(with: preview)
        try destination.close()
        let reopened = try await BackupCodec.snapshot(target.open())
        #expect(reopened.sameLedger(as: manualLedger))
    }

    @Test func emptyAndFailedExports() async throws {
        let queue = try source.open()
        let access = ShortcutExport()
        let writes = LedgerWrites()
        access.attach(queue: queue, writes: writes)
        let empty = try await access.file(at: source.url)
        #expect(try LedgerBackup.decode(empty.data).summary.isEmpty)
        try await queue.write(BackupFixture.seed)
        let latest = try await access.file(at: source.url)
        #expect(try LedgerBackup.decode(latest.data).summary.entries == 4)
        let failing = ShortcutExport(encode: { _ in throw CocoaError(.fileWriteUnknown) })
        failing.attach(queue: queue, writes: writes)
        await #expect(throws: CocoaError.self) { try await failing.file(at: source.url) }
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: LedgerBackup.decode(latest.data)))
        try await queue.write { try $0.execute(sql: "DELETE FROM preferences") }
        await #expect(throws: LedgerBackup.Invalid.self) { try await access.file(at: source.url) }
        try await queue.write { try $0.execute(sql: "DROP TABLE preferences") }
        await #expect(throws: DatabaseError.self) { try await access.file(at: source.url) }
    }

    @Test func coldNeverCreatesOrMigrates() async throws {
        let access = ShortcutExport()
        let manager = FileManager.default
        let url = source.url
        let directory = url.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        await #expect(throws: (any Error).self) { try await access.file(at: url) }
        #expect(!manager.fileExists(atPath: url.path))
        let queue = try DatabaseQueue(path: url.path)
        await #expect(throws: (any Error).self) { try await access.file(at: url) }
        #expect(try await queue.read(LedgerSchema.state) == .fresh)
        try Migrations.make().migrate(queue, upTo: "v4")
        await #expect(throws: (any Error).self) { try await access.file(at: url) }
        #expect(try await queue.read(LedgerSchema.state) == .pending)
        #expect(!manager.fileExists(atPath: StoreLocation.upgradeDirectory(for: url).path))
        #expect(!manager.fileExists(atPath: StoreLocation.safetyDirectory(for: url).path))
        try Migrations.make().migrate(queue)
        try await queue.write(BackupFixture.seed)
        let ledger = try await BackupCodec.snapshot(queue)
        let copies = SafetyCopy(ledger: url)
        let orphan = UUID()
        try copies.create(ledger, id: orphan)
        try queue.close()
        let file = try await access.file(at: url)
        #expect(try LedgerBackup.decode(file.data).sameLedger(as: ledger))
        #expect(try copies.loadCandidate(orphan) == ledger)
        #expect(!manager.fileExists(atPath: StoreLocation.upgradeDirectory(for: url).path))
    }

    @Test(arguments: [false, true])
    func coldRejectsUnverifiedPublication(probeFailure: Bool) async throws {
        try source.open().close()
        let url = source.url
        let original = try Data(contentsOf: url)
        let directory = StoreLocation.upgradeDirectory(for: url)
        let pending = directory.appending(path: "publishing.sqlite")
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        if probeFailure {
            try manager.createDirectory(at: pending, withIntermediateDirectories: false)
            #expect(throws: UpgradeFailure.migration) { try LedgerUpgrade.hasPendingPublication(at: url) }
        } else {
            try original.write(to: pending)
            #expect(try LedgerUpgrade.hasPendingPublication(at: url))
        }
        let access = ShortcutExport(coldOpened: { _ in Issue.record("Opened unverified ledger") })
        await #expect(throws: (any Error).self) { try await access.file(at: url) }
        #expect(try Data(contentsOf: url) == original)
        if probeFailure {
            #expect(try pending.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true)
        } else {
            #expect(try Data(contentsOf: pending) == original)
        }
    }

    @Test(.timeLimit(.minutes(1))) func openingDrainsColdTransactions() async throws {
        let queue = try source.open()
        try await queue.writeWithoutTransaction { database in
            try #require(String.fetchOne(database, sql: "PRAGMA journal_mode=DELETE") == "delete")
        }
        try queue.close()
        let (stream, signals) = AsyncStream<AsyncStream<Void>.Continuation>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let access = ShortcutExport(coldOpened: { reader in
            do {
                // A read-only snapshot holds a real shared lock across suspension without blocking a GRDB thread.
                let pool = try DatabasePool(path: reader.path, configuration: reader.configuration)
                let snapshot = try pool.makeSnapshot()
                let (pause, gate) = AsyncStream<Void>.makeStream()
                signals.yield(gate)
                var wait = pause.makeAsyncIterator()
                _ = await wait.next()
                try await snapshot.read { database in
                    try #require(LedgerSchema.state(database) == .current)
                    #expect(database.isInsideTransaction)
                    #expect(try String.fetchOne(database, sql: "PRAGMA journal_mode") == "delete")
                }
            } catch {
                signals.finish()
                Issue.record(error)
            }
        })
        let first = Task { try await access.file(at: source.url) }
        let releaseFirst = try #require(await iterator.next())
        let second = Task { try await access.file(at: source.url) }
        let releaseSecond = try #require(await iterator.next())
        access.beginOpening()
        #expect(!access.shouldOpen(isActive: true))
        await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
        var released = false
        let release = Task { @MainActor in
            releaseFirst.finish()
            await #expect(throws: (any Error).self) { try await first.value }
            released = true
            releaseSecond.finish()
        }
        await access.waitForColdReads()
        #expect(released)
        let writer = try source.open()
        try await writer.write(BackupFixture.seed)
        await release.value
        await #expect(throws: (any Error).self) { try await second.value }
        #expect(try await BackupCodec.snapshot(writer).summary.entries == 4)
    }

    @Test(.timeLimit(.minutes(1))) func foregroundPreemptsColdRead() async throws {
        try source.open().close()
        let (stream, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let access = ShortcutExport(coldOpened: { queue in
            #expect(queue.configuration.readonly)
            await withCheckedContinuation { _ = signals.yield($0) }
        }, encode: { ledger in
            Issue.record("Preempted cold read reached encoding")
            return try await BackupFile(ledger)
        })
        let task = Task { try await access.file(at: source.url) }
        let gate = try #require(await iterator.next())
        access.beginOpening()
        gate.resume()
        await #expect(throws: (any Error).self) { try await task.value }
    }

    @Test(.timeLimit(.minutes(1))) func openingDoesNotWaitForColdEncoding() async throws {
        try source.open().close()
        let (stream, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let access = ShortcutExport(encode: { ledger in
            await withCheckedContinuation { _ = signals.yield($0) }
            return try await BackupFile(ledger)
        })
        let task = Task { try await access.file(at: source.url) }
        let gate = try #require(await iterator.next())
        access.beginOpening()
        await access.waitForColdReads()
        gate.resume()
        await #expect(throws: (any Error).self) { try await task.value }
    }

    @Test func hotRequiresSameLiveQueue() async throws {
        let queue = try source.open()
        try target.open().close()
        let access = ShortcutExport()
        access.beginOpening()
        await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
        access.block()
        await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
        access.beginOpening()
        access.attach(queue: queue, writes: LedgerWrites())
        await #expect(throws: (any Error).self) { try await access.file(at: target.url) }
        // Only this connection fails. An accidental fallback to a fresh reader would succeed.
        try await queue.write { try $0.execute(sql: "CREATE TEMP TABLE preferences (unexpected TEXT)") }
        await #expect(throws: DatabaseError.self) { try await access.file(at: source.url) }
        _ = try await ShortcutExport().file(at: source.url)
    }

    @Test func rejectsNonExportableWrites() async throws {
        let queue = try source.open()
        let access = ShortcutExport()
        let writes = LedgerWrites()
        access.attach(queue: queue, writes: writes)
        try #require(writes.reserve())
        await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
        writes.finish()
        try await writes.restore {
            await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
        }
        #expect(writes.phase == .retired)
        await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
        let uncertain = LedgerWrites()
        access.attach(queue: queue, writes: uncertain)
        await #expect(throws: RestoreFailure.uncertain) {
            try await uncertain.restore { throw RestoreFailure.uncertain }
        }
        await #expect(throws: (any Error).self) { try await access.file(at: source.url) }
    }
}

extension ShortcutExportTests {
    enum Interruption: CaseIterable { case write, restore, reattach, cancel, block, opening }

    @Test(.timeLimit(.minutes(1)), arguments: Interruption.allCases)
    func staleSessionCannotDeliver(_ interruption: Interruption) async throws {
        let queue = try source.open()
        let writes = LedgerWrites()
        let (stream, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let access = ShortcutExport(encode: { ledger in
            let file = try await BackupFile(ledger)
            await withCheckedContinuation { _ = signals.yield($0) }
            return file
        })
        access.attach(queue: queue, writes: writes)
        let task = Task { try await access.file(at: source.url) }
        let gate = try #require(await iterator.next())
        do {
            defer { gate.resume() }
            switch interruption {
            case .write:
                try #require(writes.reserve())
                writes.finish()
            case .restore:
                let url = source.url.appendingPathExtension("json")
                try BackupFixture.data().write(to: url)
                let service = RestoreService(queue: queue)
                let preview = try await service.prepare(.file(url))
                try await writes.restore { try await service.replace(with: preview) }
                let replacement = LedgerWrites()
                #expect(replacement.revision == writes.revision)
                access.attach(queue: queue, writes: replacement)
            case .reattach: access.attach(queue: queue, writes: writes)
            case .cancel: task.cancel()
            case .block: access.block()
            case .opening: access.beginOpening()
            }
        }
        await #expect(throws: (any Error).self) { try await task.value }
    }
}
