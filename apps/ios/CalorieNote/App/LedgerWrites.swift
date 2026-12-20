import Observation

/// One per live session. Reserve synchronously on the tap, before starting a Task or joining a queue.
@MainActor @Observable
final class LedgerWrites {
    enum Phase { case ready, restoring, retired, uncertain }
    private(set) var phase = Phase.ready
    private(set) var revision = 0
    private var pending = 0
    @ObservationIgnored private var drained: CheckedContinuation<Void, Never>?
    var canExport: Bool { phase == .ready && pending == 0 }

    func reserve() -> Bool {
        guard phase == .ready else { return false }
        revision += 1
        pending += 1
        return true
    }

    func finish() {
        pending -= 1
        if pending == 0 {
            drained?.resume()
            drained = nil
        }
    }

    @discardableResult
    func enqueue(_ operation: @escaping @MainActor () async -> Void) -> Bool {
        guard reserve() else { return false }
        Task {
            defer { finish() }
            await operation()
        }
        return true
    }

    func restore(_ operation: @MainActor () async throws -> Void) async throws {
        guard phase == .ready else { throw RestoreFailure.busy }
        phase = .restoring
        if pending > 0 { await withCheckedContinuation { drained = $0 } }
        do {
            try await operation()
            phase = .retired // Only the new session may accept edits after the switch.
        } catch let failure as RestoreFailure where failure != .uncertain {
            phase = .ready
            throw failure
        } catch {
            phase = .uncertain
            throw RestoreFailure.uncertain
        }
    }
}
