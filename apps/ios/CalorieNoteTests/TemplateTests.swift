import Foundation
import GRDB
import Testing

struct TemplateTests {
    @Test func templateIdentity() async throws {
        #expect(throws: FoodDraft.Invalid.empty) {
            try FoodSpec(name: " 　\n", portion: nil, kcal: 0, category: nil)
        }
        #expect(throws: FoodDraft.Invalid.energy) {
            try FoodSpec(name: "牛奶", portion: nil, kcal: -1, category: nil)
        }
        let file = TestDatabase()
        let repo = TemplateRepository(queue: try file.open())
        let nameOnly = try FoodSpec(name: "牛奶", portion: nil, kcal: nil, category: nil)
        let zero = try FoodSpec(name: "牛奶", portion: "　\t", kcal: 0, category: nil)
        #expect(zero.portion == nil)
        let a = try await repo.save(nameOnly, id: nil)
        let b = try await repo.save(zero, id: nil)
        let items = try await repo.list()
        #expect(items.map(\.spec.kcal) == [nil, 0])
        let day = try Day("2026-05-02")
        #expect(b.spec.draft(on: day).kcalText == "0")

        _ = try await repo.save(a.spec, id: a.id)
        let before = try await repo.list()
        for id in [nil, b.id] {
            await #expect(throws: TemplateRepository.Failure.duplicate) { try await repo.save(a.spec, id: id) }
            let afterConflict = try await repo.list()
            #expect(afterConflict == before)
        }
    }

    @Test func templateLifetime() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = TemplateRepository(queue: queue, now: { 100 })
        let chosen = try Day("2026-05-02")
        let milk = try FoodSpec(name: " 牛奶 ", portion: " 250ml ", kcal: nil, category: .milk)
        let draft = milk.draft(on: chosen)
        #expect(draft.name == " 牛奶 " && draft.portion == " 250ml " && draft.category == .milk)
        let values = try draft.validated()
        #expect(values.day == chosen && values.note == nil && values.kcal == nil)

        let a = try await repo.save(milk, id: nil)
        #expect(a.createdAt == 100 && a.updatedAt == 100)
        let other = try FoodSpec(name: " 牛奶 ", portion: " 250ml ", kcal: nil, category: .drink)
        let b = try await repo.save(other, id: nil)
        let foods = FoodRepository(queue: queue)
        let entry = try await foods.save(a.spec.draft(on: chosen), id: nil)
        let entriesBefore = try await queue.read { try foods.entries(on: chosen, db: $0) }
        #expect(entriesBefore == [entry] && entry.values == values && entry.id != a.id)
        let used = try await repo.list()
        #expect(used == [a, b] && a.spec == milk)

        let later = TemplateRepository(queue: queue, now: { 200 })
        let changed = try FoodSpec(name: " 牛奶 ", portion: "500ml", kcal: nil, category: .drink)
        let edited = try await later.save(changed, id: a.id)
        #expect(edited.spec == changed && edited.id == a.id && edited.addedOrder == a.addedOrder)
        #expect(edited.createdAt == 100 && edited.updatedAt == 200)
        let items = try await later.list()
        #expect(items == [edited, b])

        let last = TemplateRepository(queue: queue, now: { 300 })
        try await last.delete(a.id)
        await #expect(throws: TemplateRepository.Failure.notFound) { try await last.delete(a.id) }
        await #expect(throws: TemplateRepository.Failure.notFound) { try await last.save(milk, id: a.id) }
        let newA = try await last.save(changed, id: nil)
        try queue.close()
        let reopened = try file.open()
        let ids = try await TemplateRepository(queue: reopened).list().map(\.id)
        #expect(ids == [b.id, newA.id] && newA.id != a.id)
        let entriesAfter = try await reopened.read { db in
            let deleted = try Int.fetchOne(db, sql: """
                SELECT count(*) FROM food_templates WHERE id=? AND deleted_at=300 AND updated_at=300
                """, arguments: [a.id.uuidString])
            #expect(deleted == 1)
            return try foods.entries(on: chosen, db: db)
        }
        #expect(entriesAfter == entriesBefore)
    }
}
