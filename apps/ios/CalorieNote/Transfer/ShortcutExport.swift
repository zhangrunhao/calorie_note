import Foundation
import GRDB

@MainActor
final class ShortcutExport {
    static let shared = ShortcutExport()

    private enum State {
        case cold, opening, blocked
        case attached(DatabaseQueue, LedgerWrites)
    }

    private struct Unavailable: Error {}
    private var generation = 0
    private var state = State.cold {
        didSet { generation += 1 }
    }
    private let coldReads = DispatchGroup()
    private let coldOpened: @Sendable (DatabaseQueue) async -> Void
    private let encode: @Sendable (LedgerBackup) async throws -> BackupFile

    init(coldOpened: @escaping @Sendable (DatabaseQueue) async -> Void = { _ in },
         encode: @escaping @Sendable (LedgerBackup) async throws -> BackupFile = { try await BackupFile($0) }) {
        self.coldOpened = coldOpened
        self.encode = encode
    }

    func shouldOpen(isActive: Bool) -> Bool {
        guard case .cold = state else { return false }
        return isActive
    }

    func beginOpening() { state = .opening }
    func block() { state = .blocked }
    func attach(queue: DatabaseQueue, writes: LedgerWrites) { state = .attached(queue, writes) }

    func waitForColdReads() async {
        await withCheckedContinuation { continuation in
            coldReads.notify(queue: .main) { continuation.resume() }
        }
    }

    func file(at url: URL) async throws -> BackupFile {
        try await file(at: url) { $0 }
    }

    // Package the attachment on the same actor turn as the final session check.
    func file<Result>(at url: URL, deliver: (BackupFile) -> Result) async throws -> Result {
        try Task.checkCancellation()
        guard url.isFileURL else { throw Unavailable() }
        let started = generation
        let ledger: LedgerBackup
        let revision: Int?
        switch state {
        case .opening, .blocked:
            throw Unavailable()
        case .cold:
            coldReads.enter()
            defer { coldReads.leave() }
            revision = nil
            ledger = try await coldSnapshot(at: url, started: started)
        case .attached(let queue, let writes):
            guard url.path == queue.path, writes.canExport else { throw Unavailable() }
            revision = writes.revision
            ledger = try await BackupCodec.snapshot(queue)
        }
        try validate(started, revision: revision)
        let file = try await encode(ledger)
        try validate(started, revision: revision)
        return deliver(file)
    }

    private func validate(_ started: Int, revision: Int?) throws {
        try Task.checkCancellation()
        guard started == generation else { throw Unavailable() }
        if case .attached(_, let writes) = state {
            guard writes.canExport, writes.revision == revision else { throw Unavailable() }
        }
    }

    @concurrent
    private nonisolated func coldSnapshot(at url: URL, started: Int) async throws -> LedgerBackup {
        guard try !LedgerUpgrade.hasPendingPublication(at: url) else { throw Unavailable() }
        var config = Configuration()
        config.readonly = true
        let queue = try DatabaseQueue(path: url.path, configuration: config)
        defer { try? queue.close() }
        guard try await queue.read(LedgerSchema.state) == .current else { throw Unavailable() }
        await coldOpened(queue)
        try await validate(started, revision: nil)
        return try await BackupCodec.snapshot(queue)
    }
}
