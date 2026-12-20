import Foundation
import GRDB
import Testing

@MainActor
struct RestoreModelTests {
    private let file = TestDatabase()

    private func preview() throws -> RestorePreview {
        let data = try LedgerBackup.decode(BackupFixture.data())
        return RestorePreview(current: data, target: data, reference: nil, rollback: false)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func latestSelectionWins(lateError: Bool) async throws {
        let (stream, signals) = AsyncStream<CheckedContinuation<RestorePreview, Error>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let model = RestoreModel(writes: LedgerWrites(), prepare: { _ in
            try await withCheckedThrowingContinuation { signals.yield($0) }
        }, replace: { _ in Issue.record("Unexpected commit") })
        let first = Task { await model.select(.safety) }
        let slow = try #require(await iterator.next())
        let second = Task { await model.select(.file(file.url)) }
        let fast = try #require(await iterator.next())
        let valid = try preview()
        fast.resume(returning: valid)
        await second.value
        if lateError { slow.resume(throwing: RestoreFailure.invalid) } else { slow.resume(returning: try preview()) }
        await first.value
        #expect(model.preview?.id == valid.id && model.failure == nil && !model.loading)
        model.cancel()
        await model.confirm(valid.id)
        #expect(model.preview == nil)
        let third = Task { await model.select(.safety) }
        let cancelled = try #require(await iterator.next())
        model.cancel()
        cancelled.resume(returning: valid)
        await third.value
        #expect(!model.loading && model.preview == nil)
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

    @Test(.timeLimit(.minutes(1))) func queuedWritesDrainBeforeSwitch() async throws {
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
            if attempts == 2 { throw CocoaError(.fileWriteOutOfSpace) }
            return try await food.save(draft, id: nil)
        }, rise: { _, _ in nil })
        let draft = FoodDraft.new(named: "样本", on: today)
        entry.enqueue(draft)
        entry.enqueue(draft)
        entry.enqueue(draft)
        #expect(!writes.canExport)
        let gate = try #require(await iterator.next())
        var submitted = false
        writes.enqueue { submitted = true }
        var completed = false
        let restoring = Task {
            try await writes.restore {
                #expect(attempts == 3 && submitted && !entry.isSaving)
                completed = true
            }
        }
        while writes.phase == .ready && !completed { await Task.yield() }
        entry.enqueue(draft)
        #expect(!completed && !writes.canExport)
        #expect(!writes.enqueue { Issue.record("New save accepted") })
        await #expect(throws: RestoreFailure.busy) { try await writes.restore {} }
        gate.resume()
        try await restoring.value
        #expect(completed && writes.phase == .retired)
        #expect(try await food.entries(on: today).count == 2)
    }

    @Test func exportsStopWhenSessionIsRetired() async throws {
        let queue = try file.open()
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let session = LedgerSession(today: try Day("2026-12-18"), load: days.load)
        let stats = StatisticsModel(session: session, repository: days)
        let review = ReviewModel(statistics: stats, make: ReviewExport(days: days).make)
        let backup = BackupModel(writes: session.writes) { try await BackupCodec.snapshot(queue) }
        await review.prepare()
        await backup.load()
        #expect(review.file != nil && backup.canExport)
        try await session.writes.restore {
            #expect(review.beginExport() == nil)
            #expect(await backup.beginExport() == nil)
        }
        #expect(review.file == nil && review.busy && !backup.canExport)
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
