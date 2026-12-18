import Foundation
import GRDB
import Testing

struct FoodRepositoryTests {
    @Test func independentAndSorted() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let low = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        let high = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002"))
        let first = FoodRepository(queue: queue, now: { 100 }, nextID: { low })
        let second = FoodRepository(queue: queue, now: { 100 }, nextID: { high })
        let day = try Day("2026-05-02")
        var draft = FoodDraft(day: day)
        draft.name = "牛奶"
        draft.kcalText = "150"
        draft.portion = "250ml"
        draft.category = .milk
        draft.note = "同内容分两笔"
        let firstEntry = try await first.save(draft, id: nil)
        let secondEntry = try await second.save(draft, id: nil)
        let original = try await queue.read { try first.entries(on: day, db: $0) }
        #expect(original == [secondEntry, firstEntry])
        #expect(firstEntry.id == low && secondEntry.id == high && firstEntry.createdAt == firstEntry.updatedAt)

        draft.portion = "500ml"
        let changed = try await second.save(draft, id: secondEntry.id)
        #expect(changed.values.kcal == 150)
        draft.kcalText = "300"
        _ = try await second.save(draft, id: secondEntry.id)
        let later = FoodRepository(queue: queue, now: { 500 })
        _ = try await later.save(FoodDraft(entry: firstEntry), id: firstEntry.id)
        let rows = try await queue.read { try first.entries(on: day, db: $0) }
        try #require(rows.map(\.id) == [high, low])
        #expect(rows[0].values.kcal == 300 && rows[0].values.note == draft.note)
        #expect(rows[1].values == firstEntry.values && rows[1].updatedAt == 500)
        #expect(rows[1].createdAt == 100)
    }

    @Test func moveAndDelete() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = FoodRepository(queue: queue)
        let today = try Day("2026-05-01")
        let yesterday = try today.adding(days: -1)
        var draft = FoodDraft(day: today)
        draft.kcalText = "600"
        draft.note = "只改日期"
        let original = try await repo.save(draft, id: nil)
        draft.day = yesterday
        let moved = try await repo.save(draft, id: original.id)
        #expect(moved.id == original.id && moved.createdAt == original.createdAt)
        let old = try await queue.read { try repo.entries(on: today, db: $0) }
        let new = try await queue.read { try repo.entries(on: yesterday, db: $0) }
        #expect(old.isEmpty && new == [moved])
        #expect(moved.values.note == draft.note && moved.values.name == nil)
        try await repo.delete(moved.id)
        await #expect(throws: FoodRepository.Failure.notFound) { try await repo.save(draft, id: moved.id) }
        try queue.close()
        let reopened = try file.open()
        try await reopened.read { database in
            let visible = try repo.entries(on: yesterday, db: database)
            let count = try Int.fetchOne(database, sql: """
                SELECT count(*) FROM food_entries WHERE deleted_at IS NOT NULL
                """)
            #expect(visible.isEmpty && count == 1)
            for table in ["daily_details", "food_templates", "calorie_rules"] {
                let rows = try Int.fetchOne(database, sql: "SELECT count(*) FROM \(table)")
                #expect(rows == 0)
            }
        }
    }
}
