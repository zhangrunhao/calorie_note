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

    @Test(.timeLimit(.minutes(1))) func latestReloadWins() async throws {
        let day = try Day("2026-12-18")
        typealias Reply = CheckedContinuation<DaySnapshot, Error>
        let (stream, requests) = AsyncStream<Reply>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let model = WeightEditModel(snapshot: snapshot(day)) { requested in
            #expect(requested == day)
            return try await withCheckedThrowingContinuation { requests.yield($0) }
        }
        let first = Task { await model.reload() }
        let oldest = try #require(await iterator.next())
        let second = Task { await model.reload() }
        let stale = try #require(await iterator.next())
        let last = Task { await model.reload() }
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
        var fail = true
        let model = WeightEditModel(snapshot: snapshot(day, grams: 64000)) { date in
            if fail {
                fail = false
                throw CocoaError(.fileReadUnknown)
            }
            return snapshot(date, grams: 66000)
        }
        #expect(model.kilograms == "64")
        model.kilograms = "63.1"
        await model.reload()
        #expect(model.loadFailed && !model.canSave && model.kilograms == "63.1")
        await model.reload()
        #expect(!model.loadFailed && model.kilograms == "66" && model.expected?.grams == 66000)
    }

    @Test func conflictAcrossMidnightReloadsOnlyOriginalDay() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let day = try Day("2026-12-18")
        let tomorrow = try day.adding(days: 1)
        let weights = WeightRepository(queue: queue)
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let opening = try await days.load(day, today: day)
        let model = WeightEditModel(snapshot: opening) { requested in
            #expect(requested == day)
            return try await days.load(requested, today: tomorrow)
        }
        model.kilograms = "63"
        let concurrent = try await weights.save(day: day, grams: 64000, expected: nil)
        let next = try await weights.save(day: tomorrow, grams: 65000, expected: nil)
        await #expect(throws: WeightRepository.Failure.changed) {
            try await weights.save(day: model.day, grams: 63000, expected: model.expected)
        }
        await model.reload()
        #expect(model.day == day && model.expected == concurrent && model.kilograms == "64")
        let corrected = try await weights.save(day: model.day, grams: 63100, expected: model.expected)
        #expect(corrected.id == concurrent.id && corrected.day == day)
        #expect(try await days.load(tomorrow, today: tomorrow).primaryWeight == next)
    }
}
