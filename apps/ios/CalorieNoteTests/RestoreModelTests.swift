import Foundation
import GRDB
import Testing

@MainActor
struct RestoreModelTests {
    private let file = TestDatabase()

    private func preview() throws -> RestorePreview {
        let source = try LedgerBackup.decodeSource(BackupFixture.data())
        return RestorePreview(current: source.ledger, target: source.ledger, reference: nil,
                              sourceVersion: source.version, originalCopy: nil)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [RestoreFailure?.none, .invalid, .newerVersion])
    func latestSelectionWins(lateError: RestoreFailure?) async throws {
        let (stream, signals) = AsyncStream<CheckedContinuation<RestorePreview, Error>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let model = RestoreModel(writes: LedgerWrites(), prepare: { _ in
            try await withCheckedThrowingContinuation { signals.yield($0) }
        }, replace: { _ in Issue.record("Unexpected commit") })
        let first = Task { await model.select(.file(file.url)) }
        let slow = try #require(await iterator.next())
        let second = Task { await model.select(.file(file.url)) }
        let fast = try #require(await iterator.next())
        let valid = try preview()
        fast.resume(returning: valid)
        await second.value
        if let lateError { slow.resume(throwing: lateError) } else { slow.resume(returning: try preview()) }
        await first.value
        #expect(model.preview?.id == valid.id && model.failure == nil && !model.loading)
        model.cancel()
        await model.confirm(valid.id)
        #expect(model.preview == nil)
        let third = Task { await model.select(.file(file.url)) }
        let cancelled = try #require(await iterator.next())
        model.cancel()
        if let lateError { cancelled.resume(throwing: lateError) } else { cancelled.resume(returning: valid) }
        await third.value
        #expect(!model.loading && model.preview == nil && model.failure == nil)
    }

    @Test func confirmOnlyOnce() async throws {
        let writes = LedgerWrites()
        var attempts = 0
        let model = RestoreModel(writes: writes, prepare: { _ in try preview() }, replace: { _ in
            attempts += 1
            if attempts == 1 { throw RestoreFailure.protection }
            await Task.yield()
        })
        await model.select(.safety)
        let first = try #require(model.preview?.id)
        await model.confirm(first)
        #expect(model.failure == .protection && model.preview == nil && writes.phase == .ready)
        await model.confirm(first)
        #expect(attempts == 1)
        await model.select(.safety)
        let next = try #require(model.preview?.id)
        await model.confirm(first)
        #expect(attempts == 1)
        let firstTap = Task { await model.confirm(next) }
        let secondTap = Task { await model.confirm(next) }
        await firstTap.value
        await secondTap.value
        #expect(attempts == 2 && writes.phase == .retired && !writes.canExport)
        #expect(!writes.enqueue { Issue.record("Old session was still writable") })
    }

    @Test func ambiguousCommitLocksSession() async throws {
        let writes = LedgerWrites()
        let model = RestoreModel(writes: writes, prepare: { _ in try preview() },
                                 replace: { _ in throw RestoreFailure.uncertain })
        await model.select(.safety)
        await model.confirm(try #require(model.preview?.id))
        #expect(model.failure == .uncertain && writes.phase == .uncertain && !writes.canExport)
        #expect(!writes.enqueue { Issue.record("Unknown state is not writable") })
        await #expect(throws: RestoreFailure.busy) { try await writes.restore {} }
    }

    @Test(.timeLimit(.minutes(1))) func independentWritesDrainBeforeSwitch() async throws {
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let today = try Day("2026-12-18")
        let session = LedgerSession(today: today) { _, _ in throw CancellationError() }
        let writes = session.writes
        let (stream, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        var attempts = 0
        let entry = FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                                   search: ReuseQuery(queue: queue).search, save: { draft in
            attempts += 1
            if attempts == 1 { await withCheckedContinuation { _ = signals.yield($0) } }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in nil })
        let spec = try FoodSpec(name: "样本", kcal: nil, category: nil)
        entry.flow.toggleContinuous()
        entry.add(spec, from: .history)
        entry.add(spec, from: .history)
        #expect(!writes.canExport)
        let gate = try #require(await iterator.next())
        var submitted = false
        writes.enqueue {
            await withCheckedContinuation { _ = signals.yield($0) }
            submitted = true
        }
        let independent = try #require(await iterator.next())
        #expect(writes.revision == 2)
        var completed = false
        let restoring = Task {
            try await writes.restore {
                #expect(attempts == 1 && submitted && !entry.isSaving)
                completed = true
            }
        }
        while writes.phase == .ready && !completed { await Task.yield() }
        entry.add(spec, from: .history)
        #expect(!completed && !writes.canExport)
        #expect(!writes.enqueue { Issue.record("New save accepted") })
        await #expect(throws: RestoreFailure.busy) { try await writes.restore {} }
        gate.resume()
        while entry.isSaving { await Task.yield() }
        entry.add(spec, from: .history)
        #expect(!entry.isSaving && !completed && writes.revision == 2)
        independent.resume()
        try await restoring.value
        #expect(completed && writes.phase == .retired)
        #expect(try await food.entries(on: today).count == 1)
    }

    @Test func exportsStopWhenSessionIsRetired() async throws {
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let session = LedgerSession(today: try Day("2026-12-18"), load: days.load)
        let backup = BackupModel(writes: session.writes) { try await BackupCodec.snapshot(queue) }
        await backup.load()
        #expect(backup.canExport)
        try await session.writes.restore {
            #expect(await backup.beginExport() == nil)
        }
        #expect(!backup.canExport)
        #expect(await backup.beginExport() == nil)
    }

    @Test func refreshFailureOnlyReloads() async throws {
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2026-12-18")
        var reads = 0
        let session = LedgerSession(today: today, restored: true) { day, current in
            reads += 1
            if reads == 1 { throw CocoaError(.fileReadUnknown) }
            return try await days.load(day, today: current)
        }
        await session.reload()
        #expect(session.readError?.contains("已恢复") == true)
        await session.reload()
        #expect(session.readError == nil && session.snapshot?.summary.day == today && reads == 2)
    }
}

extension RestoreTests {
    @Test func futureFileDoesNotReplaceAnything() async throws {
        let queue = try await setup()
        let (reference, previous) = try await keepPrevious(queue)
        let original = try await snapshot(queue)
        var service = RestoreService(queue: queue)
        let copies = service.copies
        let saved = try copies.data(for: reference)
        let future = Data(#"{"type":"calorie-note.backup","version":4,"new":{"value":1.5}}"#.utf8)
        try future.write(to: external)
        await #expect(throws: RestoreFailure.newerVersion) { try await service.prepare(.file(external)) }
        #expect(try Data(contentsOf: external) == future)
        service.copies.read = { _ in future }
        await #expect(throws: RestoreFailure.unavailable) { try await service.prepare(.safety) }
        #expect(try copies.data(for: reference) == saved)
        _ = try await reopen(queue, live: original, safety: previous, reference: reference)
    }
}
