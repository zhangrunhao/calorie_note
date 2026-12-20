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

    @Test func dailyEdit() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let day = try Day("2026-12-18")
        let other = try day.adding(days: 1)
        let repo = WeightRepository(queue: queue, now: { 10 })
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await days.apply([.mode(.exclude)], on: day, today: day)
        try await queue.write { try $0.execute(sql: "UPDATE preferences SET default_weight_tag='night'") }
        let first = try await repo.save(day: day, grams: 65200, expected: nil)
        #expect(first.tag == nil && first.kilograms == "65.2")
        _ = try await repo.save(day: other, grams: 64000, expected: nil)
        let later = WeightRepository(queue: queue, now: { 20 })
        let saved = try await later.save(day: day, grams: 65350, expected: first)
        #expect(saved.id == first.id && saved.tag == nil && saved.grams == 65350)
        #expect(saved.createdAt == 10 && saved.updatedAt == 20 && saved.kilograms == "65.35")
        let updated = try await days.load(day, today: day)
        #expect(updated.weights == [saved] && updated.summary.mode == .exclude)
        #expect(try await days.load(other, today: day).weights.map(\.grams) == [64000])
        await #expect(throws: WeightEntry.Invalid.self) {
            try await repo.save(day: day, grams: 65351, expected: saved)
        }
    }

    @Test(arguments: [false, true])
    func taggedHistory(both: Bool) async throws {
        let file = TestDatabase()
        let queue = try file.open()
        try await queue.write { database in
            try BackupFixture.seed(database)
            if !both { try database.execute(sql: "DELETE FROM weight_entries WHERE tag_code='morning'") }
        }
        let day = try Day("2026-12-07")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let before = try await days.load(day, today: day)
        let current = try #require(before.primaryWeight)
        #expect(current.tag == (both ? .morning : .night))
        let saved = try await WeightRepository(queue: queue).save(day: day, grams: 61200, expected: current)
        #expect(saved.id == current.id && saved.tag == current.tag)
        let after = try await days.load(day, today: day)
        #expect(after.primaryWeight == saved && after.weights.count == before.weights.count)
        #expect(after.weights.filter { $0.id != saved.id } == before.weights.filter { $0.id != saved.id })
    }

    @Test func staleEdit() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = WeightRepository(queue: queue)
        let day = try Day("2026-12-18")
        let first = try await repo.save(day: day, grams: 65000, expected: nil)
        await #expect(throws: WeightRepository.Failure.changed) {
            try await repo.save(day: day, grams: 65000, expected: nil)
        }
        let old = try await repo.save(day: day, grams: 66000, expected: first)
        await #expect(throws: WeightRepository.Failure.changed) {
            try await repo.save(day: day, grams: 67000, expected: first)
        }
        try await queue.write { try $0.execute(sql: "UPDATE weight_entries SET deleted_at=1") }
        await #expect(throws: WeightRepository.Failure.changed) {
            try await repo.save(day: day, grams: 67000, expected: old)
        }
        let new = try await repo.save(day: day, grams: 66000, expected: nil)
        #expect(new.id != old.id)
        await #expect(throws: WeightRepository.Failure.changed) {
            try await repo.save(day: day, grams: 65350, expected: old)
        }
        #expect(try await queue.read { try WeightRepository.entries(on: day, db: $0) } == [new])
    }
}
