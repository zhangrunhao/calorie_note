import Foundation
import GRDB
import Testing

struct TemplateTests {
    @Test func templateIdentity() async throws {
        #expect(throws: FoodDraft.Invalid.empty) {
            try FoodSpec(name: " 　\n", kcal: 0, category: nil)
        }
        #expect(throws: FoodDraft.Invalid.energy) {
            try FoodSpec(name: "牛奶", kcal: -1, category: nil)
        }
        let file = TestDatabase()
        let repo = TemplateRepository(queue: try file.open())
        let nameOnly = try FoodSpec(name: "牛奶", kcal: nil, category: nil)
        let zero = try FoodSpec(name: "牛奶", kcal: 0, category: nil)
        let unknown = try await repo.save(nameOnly, id: nil)
        let explicitZero = try await repo.save(zero, id: nil)
        let items = try await repo.list()
        #expect(items.map(\.spec.kcal) == [nil, 0])
        let day = try Day("2026-05-02")
        #expect(explicitZero.spec.draft(on: day).kcalText == "0")

        _ = try await repo.save(unknown.spec, id: unknown.id)
        let before = try await repo.list()
        for id in [nil, explicitZero.id] {
            await #expect(throws: TemplateRepository.Failure.duplicate) { try await repo.save(unknown.spec, id: id) }
            let afterConflict = try await repo.list()
            #expect(afterConflict == before)
        }
    }

    @Test func templateLifetime() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = TemplateRepository(queue: queue, now: { 100 })
        let chosen = try Day("2026-05-02")
        let milk = try FoodSpec(name: " 牛奶250ml ", kcal: nil, category: .milk)
        let draft = milk.draft(on: chosen)
        #expect(draft.name == " 牛奶250ml " && draft.category == .milk)
        let values = try draft.validated()
        #expect(values.day == chosen && values.note == nil && values.kcal == nil)

        let first = try await repo.save(milk, id: nil)
        #expect(first.createdAt == 100 && first.updatedAt == 100)
        let other = try FoodSpec(name: " 牛奶250ml ", kcal: nil, category: .drink)
        let second = try await repo.save(other, id: nil)
        let foods = FoodRepository(queue: queue)
        let entry = try await foods.save(first.spec.draft(on: chosen), id: nil)
        let entriesBefore = try await queue.read { try foods.entries(on: chosen, db: $0) }
        #expect(entriesBefore == [entry] && entry.values == values && entry.id != first.id)
        let used = try await repo.list()
        #expect(used == [first, second] && first.spec == milk)

        let later = TemplateRepository(queue: queue, now: { 200 })
        let changed = try FoodSpec(name: " 牛奶500ml ", kcal: nil, category: .drink)
        let edited = try await later.save(changed, id: first.id)
        #expect(edited.spec == changed && edited.id == first.id && edited.addedOrder == first.addedOrder)
        #expect(edited.createdAt == 100 && edited.updatedAt == 200)
        let items = try await later.list()
        #expect(items == [edited, second])

        let last = TemplateRepository(queue: queue, now: { 300 })
        try await last.delete(first.id)
        await #expect(throws: TemplateRepository.Failure.notFound) { try await last.delete(first.id) }
        await #expect(throws: TemplateRepository.Failure.notFound) { try await last.save(milk, id: first.id) }
        let readded = try await last.save(changed, id: nil)
        try queue.close()
        let reopened = try file.open()
        let ids = try await TemplateRepository(queue: reopened).list().map(\.id)
        #expect(ids == [second.id, readded.id] && readded.id != first.id)
        let entriesAfter = try await reopened.read { database in
            let deleted = try Int.fetchOne(database, sql: """
                SELECT count(*) FROM food_templates WHERE id=? AND deleted_at=300 AND updated_at=300
                """, arguments: [first.id.uuidString])
            #expect(deleted == 1)
            return try foods.entries(on: chosen, db: database)
        }
        #expect(entriesAfter == entriesBefore)
    }
}
