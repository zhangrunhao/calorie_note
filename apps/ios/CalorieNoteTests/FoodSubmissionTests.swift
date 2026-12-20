import Foundation
import Testing

@MainActor
struct FoodSubmissionTests {
    @Test(.timeLimit(.minutes(1))) func oneSaveOneCommit() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let day = try Day("2026-05-05")
        var draft = FoodDraft.new(named: "苹果", on: day)
        draft.kcalText = "100"
        let change = FoodChange.save(draft, id: nil)
        let (stream, signals) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var starts = stream.makeAsyncIterator()
        var writes = 0
        var commits = 0
        let model = FoodSubmission { action in
            writes += 1
            if writes == 1 {
                await withCheckedContinuation { gate in _ = signals.yield(gate) }
            }
            return try await action.perform(using: food)
        }
        let first = Task { await model.submit(change) { _ in commits += 1 } }
        let gate = try #require(await starts.next())
        #expect(model.isSubmitting)
        await model.submit(change) { _ in commits += 1 }
        gate.resume()
        await first.value
        signals.finish()
        #expect(writes == 1 && commits == 1 && !model.isSubmitting)
        model.prepare()
        await model.submit(change) { _ in commits += 1 }
        let entries = try await queue.read { try food.entries(on: day, db: $0) }
        #expect(entries.count == 2 && commits == 2)
    }

    @Test func retryByPhase() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let date = try Day("2026-05-03")
        var reads = 0
        let session = LedgerSession(today: date) { day, today in
            reads += 1
            if reads == 1 { throw CocoaError(.fileReadUnknown) }
            return try await days.load(day, today: today)
        }
        var draft = FoodDraft(day: date)
        draft.name = "  测试名称 "
        draft.kcalText = "150"
        var committed: [Day?] = []
        var failedSave = false
        var failedDelete = false
        let model = FoodSubmission { change in
            switch change {
            case .save where !failedSave:
                failedSave = true
                throw CocoaError(.fileWriteOutOfSpace)
            case .delete where !failedDelete:
                failedDelete = true
                throw CocoaError(.fileWriteOutOfSpace)
            default: break
            }
            return try await change.perform(using: food)
        }
        func saved(_ day: Day?) {
            committed.append(day)
            session.didWrite(on: day)
        }
        await model.submit(.save(draft, id: nil), onCommitted: saved)
        #expect(committed.isEmpty && model.writeError != nil && !model.isSubmitting)
        await model.submit(.save(draft, id: nil), onCommitted: saved)
        await session.reload()
        #expect(model.writeError == nil && session.readError != nil)
        await session.reload()
        let entry = try #require(session.snapshot?.entries.first)
        #expect(session.snapshot?.entries.count == 1 && reads == 2 && committed == [date])
        #expect(entry.values.name == "  测试名称 " && entry.values.kcal == 150)
        model.prepare()
        await model.submit(.delete(entry.id), onCommitted: saved)
        #expect(model.writeError != nil && committed.count == 1)
        await model.submit(.delete(entry.id), onCommitted: saved)
        await session.reload()
        #expect(committed == [date, nil] && session.snapshot?.entries.isEmpty == true)
    }
}
