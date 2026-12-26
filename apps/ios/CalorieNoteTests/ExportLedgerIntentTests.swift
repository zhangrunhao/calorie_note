import AppIntents
import Foundation
import Testing
import UniformTypeIdentifiers

@MainActor
struct ExportLedgerIntentTests {
    @Test func returnsJSONFile() async throws {
        let source = TestDatabase()
        let queue = try source.open()
        try await queue.write(BackupFixture.seed)
        let access = ShortcutExport()
        let writes = LedgerWrites()
        access.attach(queue: queue, writes: writes)
        let file = try await ExportLedgerIntent.attachment(using: access, at: source.url)
        #expect(file.type == .json)
        #expect(file.filename.wholeMatch(of: /calorie-note-backup_[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{6}\.json/) != nil)
        let decoded = try LedgerBackup.decodeSource(file.data)
        #expect(decoded.version == .version3)
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: decoded.ledger))
        try #require(writes.reserve())
        defer { writes.finish() }
        await #expect(throws: ExportLedgerIntent.Failure.self) {
            try await ExportLedgerIntent.attachment(using: access, at: source.url)
        }
    }

    @Test func missingLedgerFailsPrivately() async {
        let source = TestDatabase()
        await #expect(throws: ExportLedgerIntent.Failure.self) {
            try await ExportLedgerIntent.attachment(using: ShortcutExport(), at: source.url)
        }
        #expect(!FileManager.default.fileExists(atPath: source.url.path))
    }

    @Test func backgroundStartDoesNotOpenLedger() throws {
        let access = ShortcutExport()
        let source = TestDatabase()
        var openings = 0
        func activate(_ active: Bool) {
            guard access.shouldOpen(isActive: active) else { return }
            access.beginOpening()
            openings += 1
        }
        activate(false)
        #expect(openings == 0)
        activate(true)
        activate(true)
        #expect(openings == 1)
        access.block()
        activate(false)
        activate(true)
        #expect(openings == 1)
        access.beginOpening()
        let queue = try source.open()
        access.attach(queue: queue, writes: LedgerWrites())
        activate(true)
        #expect(openings == 1)
        try queue.close()
    }
}
