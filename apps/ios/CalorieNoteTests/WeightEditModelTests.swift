import Foundation
import Testing

@MainActor
struct WeightEditModelTests {
    private func snapshot(_ day: Day, grams: Int64? = nil) -> DaySnapshot {
        let facts = DayFacts(day: day, kcals: [], target: nil, delta: nil, mode: .auto)
        var result = DaySnapshot(entries: [], summary: CalorieEngine.evaluate(facts, today: day))
        if let grams {
            result.weights = [WeightEntry(id: UUID(), day: day, grams: grams, tag: nil, createdAt: 1, updatedAt: 1)]
        }
        return result
    }

    @Test(.timeLimit(.minutes(1))) func latestSelectionWins() async throws {
        let day = try Day("2026-12-18")
        let other = try day.adding(days: 1)
        typealias Reply = CheckedContinuation<DaySnapshot, Error>
        let (stream, requests) = AsyncStream<Reply>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let model = WeightEditModel(snapshot: snapshot(other)) { _ in
            try await withCheckedThrowingContinuation { requests.yield($0) }
        }
        let first = Task { await model.select(day) }
        let oldest = try #require(await iterator.next())
        let second = Task { await model.select(other) }
        let stale = try #require(await iterator.next())
        let last = Task { await model.select(day) }
        let current = try #require(await iterator.next())
        #expect(!model.canSave)
        let latest = snapshot(day, grams: 65350)
        current.resume(returning: latest)
        await last.value
        stale.resume(throwing: CocoaError(.fileReadUnknown))
        await second.value
        oldest.resume(returning: snapshot(day, grams: 66000))
        await first.value
        requests.finish()
        #expect(model.expected == latest.primaryWeight && model.canSave)
        #expect(model.day == day && model.kilograms == "65.35" && !model.loadFailed)
    }

    @Test func prefillAndRecovery() async throws {
        let day = try Day("2026-12-18")
        let other = try day.adding(days: 1)
        var fail = true
        let model = WeightEditModel(snapshot: snapshot(day, grams: 64000)) { date in
            if fail {
                fail = false
                throw CocoaError(.fileReadUnknown)
            }
            return snapshot(date, grams: date == day ? 64000 : nil)
        }
        #expect(model.kilograms == "64")
        // A text field can commit its initial display string when it loses focus.
        model.kilograms = "64"
        await model.select(other)
        #expect(model.loadFailed && !model.canSave)
        await model.select(other)
        #expect(!model.loadFailed && model.kilograms.isEmpty)
        model.kilograms = "63.1"
        await model.select(try other.adding(days: 1))
        #expect(model.kilograms == "63.1" && model.expected == nil)
        await model.select(day)
        #expect(model.kilograms == "64" && model.expected?.grams == 64000)
    }
}
