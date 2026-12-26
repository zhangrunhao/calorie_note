import Foundation
import GRDB

enum RestoreSource: Sendable { case file(URL), safety }

enum RestoreFailure: Error {
    case selection, invalid, newerVersion, unavailable, read, changed, protection, replacement, uncertain, busy
}

struct RestorePreview: Sendable, Identifiable {
    let id = UUID()
    let current: LedgerBackup
    let target: LedgerBackup
    let reference: String?
    let sourceVersion: LedgerBackup.Version
    let originalCopy: Data?
    var rollback: Bool { originalCopy != nil }
}

struct RestoreService: Sendable {
    enum Stage: Sendable { case protected, cleared, referenced, committed, checking, cleanup }
    let queue: DatabaseQueue
    var copies: SafetyCopy
    var checkpoint: @Sendable (Stage) throws -> Void = { _ in }
    var now: @Sendable () -> Int64 = { Int64(Date.now.timeIntervalSince1970 * 1_000) }

    init(queue: DatabaseQueue) {
        self.queue = queue
        copies = SafetyCopy(ledger: URL(fileURLWithPath: queue.path))
    }

    func available() async -> LedgerBackup? {
        guard let reference = try? await queue.read(SafetyCopy.reference) else { return nil }
        return try? copies.load(reference)
    }

    func prepare(_ source: RestoreSource) async throws -> RestorePreview {
        let current: LedgerBackup
        let reference: String?
        do {
            (current, reference) = try await queue.read { database in
                try (BackupCodec.capture(database, createdAt: now()), SafetyCopy.reference(database))
            }
        } catch { throw RestoreFailure.read }
        try Task.checkCancellation()
        let data: Data
        let originalCopy: Data?
        switch source {
        case .file(let url):
            do { data = try readFile(url) } catch { throw RestoreFailure.selection }
            originalCopy = nil
        case .safety:
            guard let reference, let saved = try? copies.data(for: reference) else { throw RestoreFailure.unavailable }
            data = saved
            originalCopy = saved
        }
        let decoded: (version: LedgerBackup.Version, ledger: LedgerBackup)
        do {
            decoded = try LedgerBackup.decodeSource(data)
        } catch is LedgerBackup.TooNew where originalCopy == nil {
            throw RestoreFailure.newerVersion
        } catch {
            throw originalCopy == nil ? RestoreFailure.invalid : RestoreFailure.unavailable
        }
        try Task.checkCancellation()
        do { try trial(decoded.ledger) } catch { throw RestoreFailure.invalid }
        try Task.checkCancellation()
        return RestorePreview(current: current, target: decoded.ledger, reference: reference,
                              sourceVersion: decoded.version, originalCopy: originalCopy)
    }

    private func readFile(_ url: URL) throws -> Data {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    // An isolated in-memory database runs all real migrations, without leaving a scratch file on interruption.
    private func trial(_ target: LedgerBackup) throws {
        let temporary = try DatabaseQueue()
        defer { try? temporary.close() }
        try Migrations.make().migrate(temporary)
        try temporary.write { database in
            try BackupCodec.clear(database)
            try install(target, in: database)
        }
    }

    private func install(_ target: LedgerBackup, in database: Database) throws {
        try BackupCodec.insert(target, into: database)
        let result = try BackupCodec.capture(database, createdAt: target.createdAt)
        guard result == target, result.summary == target.summary else { throw LedgerBackup.Invalid() }
    }

    func replace(with preview: RestorePreview) async throws {
        let candidate = UUID()
        do {
            try await queue.write { database in
                try protect(preview, candidate: candidate, in: database)
                try checkpoint(.protected)
                try BackupCodec.clear(database)
                try checkpoint(.cleared)
                try install(preview.target, in: database)
                try SafetyCopy.reference(candidate, in: database)
                try checkpoint(.referenced)
            }
            try checkpoint(.committed)
        } catch let failure as BeforeReplacement {
            throw failure.reason
        } catch {
            // COMMIT can succeed even if the caller doesn't receive its acknowledgement.
            // Never replay the transaction. Check both the ID and all rows on a fresh connection.
            guard let committed = try? committed(preview, candidate: candidate) else {
                throw RestoreFailure.uncertain
            }
            guard committed else { throw RestoreFailure.replacement }
        }
        do {
            try checkpoint(.cleanup)
            try await queue.write(copies.clean)
        } catch {
            // This is not a failed restore. Retry cleanup on the next successful open.
        }
    }

    private struct BeforeReplacement: Error { let reason: RestoreFailure }

    private func protect(_ preview: RestorePreview, candidate: UUID, in database: Database) throws {
        let current: LedgerBackup
        let reference: String?
        do {
            current = try BackupCodec.capture(database, createdAt: now())
            reference = try SafetyCopy.reference(database)
        } catch { throw BeforeReplacement(reason: .read) }
        guard current.sameLedger(as: preview.current), reference == preview.reference else {
            throw BeforeReplacement(reason: .changed)
        }
        // Two different legacy copies can normalize to the same ledger.
        if let original = preview.originalCopy {
            guard let reference, (try? copies.data(for: reference)) == original else {
                throw BeforeReplacement(reason: .changed)
            }
        }
        guard candidate.uuidString != reference else { throw BeforeReplacement(reason: .protection) }
        do { try copies.create(current, id: candidate) } catch { throw BeforeReplacement(reason: .protection) }
    }

    private func committed(_ preview: RestorePreview, candidate: UUID) throws -> Bool {
        try checkpoint(.checking)
        var config = Configuration()
        config.readonly = true
        let fresh = try DatabaseQueue(path: queue.path, configuration: config)
        defer { try? fresh.close() }
        return try fresh.read { database in
            let reference = try SafetyCopy.reference(database)
            let live = try BackupCodec.capture(database, createdAt: 0)
            if reference == candidate.uuidString, live.sameLedger(as: preview.target),
               try copies.loadCandidate(candidate).sameLedger(as: preview.current) { return true }
            if reference == preview.reference, live.sameLedger(as: preview.current) { return false }
            throw RestoreFailure.uncertain
        }
    }
}
