import Foundation
import GRDB
import Testing

struct SafetyCopyTests {
    private let file = TestDatabase()

    @Test(arguments: [1, 2])
    func legacyRollbackChecksOriginalBytes(_ version: Int) async throws {
        let queue = try file.open()
        let copies = SafetyCopy(ledger: file.url)
        let id = UUID()
        let url = copies.url(for: id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = try #require(String(data: BackupFixture.data(), encoding: .utf8))
            .replacingOccurrences(of: "\"version\": 1", with: "\"version\": \(version)")
        let data = Data(text.utf8)
        try data.write(to: url)
        try await queue.write { try SafetyCopy.reference(id, in: $0) }
        try queue.close()
        let reopened = try file.open()
        let service = RestoreService(queue: reopened)
        let preview = try await service.prepare(.safety)
        #expect(preview.rollback && preview.sourceVersion.rawValue == Int64(version))
        #expect(preview.target.summary.weights == 1 && !preview.target.summary.isEmpty)
        #expect(try Data(contentsOf: url) == data)
        for (before, after) in [("62230", "62240"), ("exclude", "auto")] {
            let changed = Data(text.replacingOccurrences(of: before, with: after).utf8)
            try changed.write(to: url)
            #expect(await service.available() == preview.target)
            await #expect(throws: RestoreFailure.changed) { try await service.replace(with: preview) }
            #expect(try await reopened.read(SafetyCopy.reference) == id.uuidString)
            #expect(try await BackupCodec.snapshot(reopened).sameLedger(as: preview.current))
        }
        try data.write(to: url)
        let verified = try await service.prepare(.safety)
        try await service.replace(with: verified)
        #expect(try await BackupCodec.snapshot(reopened).sameLedger(as: verified.target))
        let reference = try #require(try await reopened.read(SafetyCopy.reference))
        let saved = try LedgerBackup.decodeSource(copies.data(for: reference))
        #expect(saved.version == .version3 && saved.ledger.sameLedger(as: verified.current))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func candidateDoesNotReplaceCurrent() throws {
        let queue = try file.open()
        let copies = SafetyCopy(ledger: file.url)
        let old = try LedgerBackup.decode(BackupFixture.data())
        let current = UUID()
        try copies.create(old, id: current)
        try queue.write { try SafetyCopy.reference(current, in: $0) }
        let fresh = try queue.read { try BackupCodec.capture($0, createdAt: 123) }
        let next = UUID()
        try copies.create(fresh, id: next)
        #expect(try copies.load(next.uuidString) == fresh)
        #expect(try copies.load(current.uuidString) == old)
        #expect(try queue.read(SafetyCopy.reference) == current.uuidString)
        let url = copies.url(for: next)
        let flags = try url.resourceValues(forKeys: [.isExcludedFromBackupKey, .fileProtectionKey])
        #expect(flags.isExcludedFromBackup == true)
        #if targetEnvironment(simulator)
        // Simulator may report its default even after a successful explicit protection request.
        #expect(flags.fileProtection == .complete || flags.fileProtection == .completeUntilFirstUserAuthentication)
        #else
        #expect(flags.fileProtection == .complete)
        #endif
        #expect(throws: (any Error).self) { try copies.create(fresh, id: current) }
        #expect(throws: (any Error).self) { try copies.load("../\(current.uuidString)") }
        #expect(throws: (any Error).self) { try copies.load(UUID().uuidString) }
        #expect(try copies.load(current.uuidString) == old)
        try queue.close()
        let reopened = try file.open()
        #expect(try reopened.read(SafetyCopy.reference) == current.uuidString)
        #expect(try copies.load(current.uuidString) == old)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func failedCandidateIsNotPublished() throws {
        let queue = try file.open()
        let copies = SafetyCopy(ledger: file.url)
        let data = try LedgerBackup.decode(BackupFixture.data())
        let current = UUID()
        try copies.create(data, id: current)
        try queue.write { try SafetyCopy.reference(current, in: $0) }
        for failure in [CocoaError.Code.fileWriteOutOfSpace, .fileWriteNoPermission] {
            let broken = SafetyCopy(ledger: file.url, write: { _, _ in throw CocoaError(failure) })
            #expect(throws: (any Error).self) { try broken.create(data, id: UUID()) }
        }
        let corrupt = SafetyCopy(ledger: file.url, read: { _ in Data() })
        #expect(throws: (any Error).self) { try corrupt.create(data, id: UUID()) }
        let legacy = SafetyCopy(ledger: file.url, read: { _ in try BackupFixture.data() })
        #expect(throws: LedgerBackup.Invalid.self) { try legacy.create(data, id: UUID()) }
        let wrong = try queue.read { try BackupCodec.capture($0, createdAt: data.createdAt).encoded() }
        let replaced = SafetyCopy(ledger: file.url, read: { _ in wrong })
        #expect(throws: (any Error).self) { try replaced.create(data, id: UUID()) }
        #expect(try queue.read(SafetyCopy.reference) == current.uuidString)
        #expect(try copies.load(current.uuidString) == data)
    }
}
