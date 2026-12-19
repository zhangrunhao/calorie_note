import Foundation
import GRDB
import Testing

struct WeightTests {
    @Test func precision() throws {
        for (input, grams) in [("65", 65000), ("65.2", 65200), ("65.35", 65350), ("0.01", 10)] {
            #expect(try WeightEntry.parseGrams(input) == Int64(grams))
        }
        for invalid in ["", "0", "0.00", "-1", "+1", "1.234", "65.350", "65..2", "6e1", "9223372036854776"] {
            #expect(throws: WeightEntry.Invalid.self) { try WeightEntry.parseGrams(invalid) }
        }
    }

    @Test func tagsAndReplacement() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let day = try Day("2026-12-18")
        let other = try day.adding(days: 1)
        let weights = WeightRepository(queue: queue, now: { 10 })
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await days.apply([.mode(.exclude)], on: day, today: day)
        let first = try await weights.save(day: day, grams: 65200, tag: .morning)
        guard case .saved(let morning) = first else { Issue.record("First save asked to replace"); return }
        _ = try await weights.save(day: day, grams: 65800, tag: .night)
        _ = try await weights.save(day: other, grams: 64000, tag: .morning)
        let conflict = try await weights.save(day: day, grams: 65350, tag: .morning)
        #expect(conflict == .confirm(morning))
        let unchanged = try await days.load(day, today: day)
        #expect(unchanged.weights.count == 2 && unchanged.weights.contains(morning))
        #expect(unchanged.defaultWeightTag == .morning && unchanged.summary.mode == .exclude)
        let later = WeightRepository(queue: queue, now: { 20 })
        let result = try await later.save(day: day, grams: 65350, tag: .morning, replacing: morning)
        guard case .saved(let saved) = result else { Issue.record("Expected a confirmed update"); return }
        #expect(saved.id == morning.id && saved.createdAt == 10 && saved.updatedAt == 20)
        #expect(saved.kilograms == "65.35")
        let updated = try await days.load(day, today: day)
        #expect(updated.weights.map(\.grams).sorted() == [65350, 65800])
        #expect(try await days.load(other, today: day).weights.map(\.grams) == [64000])
        try await queue.write { try $0.execute(sql: "UPDATE preferences SET default_weight_tag='night'") }
        let empty = try await days.load(day.adding(days: -1), today: day)
        #expect(empty.weights.isEmpty && empty.defaultWeightTag == .night)
    }

    @Test func staleConfirmation() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let weights = WeightRepository(queue: queue)
        let day = try Day("2026-12-18")
        let first = try await weights.save(day: day, grams: 65000, tag: .morning)
        guard case .saved(let original) = first else { Issue.record("Missing morning"); return }
        let edit = try await weights.save(day: day, grams: 66000, tag: .morning, replacing: original)
        guard case .saved(let updated) = edit else { Issue.record("Missing replacement"); return }
        let stale = try await weights.save(day: day, grams: 67000, tag: .morning, replacing: original)
        #expect(stale == .confirm(updated))
        try await queue.write { try $0.execute(sql: "UPDATE weight_entries SET deleted_at=1") }
        await #expect(throws: WeightRepository.Failure.changed) {
            try await weights.save(day: day, grams: 67000, tag: .morning, replacing: updated)
        }
        let again = try await weights.save(day: day, grams: 66000, tag: .morning)
        guard case .saved(let new) = again else { Issue.record("Deletion should free tag"); return }
        #expect(new.id != updated.id)
        #expect(try await weights.save(day: day, grams: 67000, tag: .morning, replacing: updated) == .confirm(new))
    }
}
