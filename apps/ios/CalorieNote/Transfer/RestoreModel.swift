import Foundation
import Observation

@MainActor @Observable
final class RestoreModel {
    typealias Prepare = @MainActor (RestoreSource) async throws -> RestorePreview
    typealias Replace = @MainActor (RestorePreview) async throws -> Void
    private(set) var preview: RestorePreview?
    private(set) var failure: RestoreFailure?
    private(set) var loading = false
    private(set) var committing = false
    private let prepare: Prepare
    private let replace: Replace
    private let writes: LedgerWrites

    init(writes: LedgerWrites, prepare: @escaping Prepare, replace: @escaping Replace) {
        self.writes = writes
        self.prepare = prepare
        self.replace = replace
    }

    @ObservationIgnored private var request = 0

    func select(_ source: RestoreSource) async {
        guard !committing, writes.phase == .ready else { return }
        cancel()
        let token = request
        loading = true
        defer { if request == token { loading = false } }
        do {
            let result = try await prepare(source)
            guard token == request, !Task.isCancelled else { return }
            preview = result
        } catch {
            guard token == request, !Task.isCancelled else { return }
            failure = error as? RestoreFailure ?? .invalid
        }
    }

    func cancel() {
        guard !committing else { return }
        request += 1
        loading = false
        preview = nil
        failure = nil
    }

    func selectionFailed() {
        guard !committing else { return }
        cancel()
        failure = .selection
    }

    func confirm(_ id: UUID) async {
        guard !committing, let selected = preview, selected.id == id else { return }
        committing = true
        defer { committing = false }
        do {
            try await writes.restore { try await replace(selected) }
        } catch {
            failure = error as? RestoreFailure ?? .uncertain
        }
        preview = nil
    }
}
