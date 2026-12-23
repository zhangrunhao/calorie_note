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
        #expect(items.map(\.spec.kcal) == [0, nil])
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

    @Test func orderSurvivesEditReuseAndReopen() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = TemplateRepository(queue: queue)
        let second = try await repo.save(FoodSpec(name: "茶B", kcal: nil, category: nil), id: nil)
        let first = try await repo.save(FoodSpec(name: "茶A", kcal: nil, category: nil), id: nil)
        try await queue.write { database in
            try database.execute(sql: "UPDATE food_templates SET added_order=? WHERE name='茶B'",
                                 arguments: [Int64.max])
        }
        #expect(try await repo.list().map(\.addedOrder) == [1, Int64.max])
        let third = try await repo.save(FoodSpec(name: "茶C", kcal: 10, category: nil), id: nil)
        let before = [third.id, first.id, second.id]
        #expect(try await repo.list().map(\.id) == before)
        let after = [second.id, third.id, first.id]
        try await repo.reorder(after, expected: before)
        let updated = try await repo.save(FoodSpec(name: "茶C", kcal: 12, category: nil), id: third.id)
        let draft = try updated.spec.draft(on: Day("2026-05-02"))
        _ = try await FoodRepository(queue: queue).save(draft, id: nil)
        #expect(try await ReuseQuery(queue: queue).search("茶").templates.map(\.id) == after)
        #expect(updated.createdAt == third.createdAt && updated.addedOrder == 2)
        try queue.close()
        let reopened = TemplateRepository(queue: try file.open())
        #expect(try await reopened.list().map(\.id) == after)
    }

    @Test func rejectsInvalidOrderAndRollsBackSecondPhase() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = TemplateRepository(queue: queue)
        let first = try await repo.save(FoodSpec(name: "苹果", kcal: nil, category: nil), id: nil)
        let second = try await repo.save(FoodSpec(name: "雪梨", kcal: nil, category: nil), id: nil)
        let before = try await repo.list()
        let ids = before.map(\.id)
        let moved = [first.id, second.id]
        for invalid in [[first.id], [first.id, first.id], [UUID(), second.id]] {
            await #expect(throws: TemplateRepository.Failure.invalidOrder) {
                try await repo.reorder(invalid, expected: ids)
            }
        }
        await #expect(throws: TemplateRepository.Failure.invalidOrder) {
            try await repo.reorder(ids, expected: moved)
        }
        try await queue.write { database in
            try database.execute(sql: """
                CREATE TRIGGER reject_final_order BEFORE UPDATE OF added_order ON food_templates
                WHEN NEW.added_order = 2 AND OLD.added_order > 2
                BEGIN SELECT RAISE(ABORT, 'final order'); END;
                """)
        }
        await #expect(throws: DatabaseError.self) { try await repo.reorder(moved, expected: ids) }
        #expect(try await repo.list() == before)
        await #expect(throws: DatabaseError.self) {
            try await repo.save(FoodSpec(name: "茶", kcal: nil, category: nil), id: nil)
        }
        #expect(try await repo.list() == before)
    }

    @Test func legacyPortionsStayWithTheirIDs() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let repo = TemplateRepository(queue: queue)
        let milk = try FoodSpec(name: "牛奶", kcal: nil, category: nil)
        let first = try await repo.save(milk, id: nil)
        let other = UUID()
        try await queue.write { database in
            try database.execute(sql: """
                UPDATE food_templates SET default_portion='小杯';
                INSERT INTO food_templates(id,name,default_portion,added_order,created_at,updated_at)
                VALUES (?,'牛奶','大杯',?,1,1)
                """, arguments: [other.uuidString, Int64.max])
        }
        let query = ReuseQuery(queue: queue)
        #expect(try await query.search("牛").templates.map(\.id) == [first.id])
        await #expect(throws: TemplateRepository.Failure.duplicate) { try await repo.save(milk, id: nil) }
        try await repo.reorder([other, first.id], expected: [first.id, other])
        #expect(try await query.search("牛").templates.map(\.id) == [other])
        let portions = try await queue.read {
            try String.fetchAll($0, sql: "SELECT default_portion FROM food_templates ORDER BY added_order")
        }
        #expect(portions == ["大杯", "小杯"])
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
        #expect(used.map(\.id) == [second.id, first.id] && first.spec == milk)

        let later = TemplateRepository(queue: queue, now: { 200 })
        let changed = try FoodSpec(name: " 牛奶500ml ", kcal: nil, category: .drink)
        let edited = try await later.save(changed, id: first.id)
        #expect(edited.spec == changed && edited.id == first.id && edited.addedOrder == used.last?.addedOrder)
        #expect(edited.createdAt == 100 && edited.updatedAt == 200)
        let items = try await later.list()
        #expect(items == [second, edited])

        let last = TemplateRepository(queue: queue, now: { 300 })
        try await last.delete(first.id)
        await #expect(throws: TemplateRepository.Failure.notFound) { try await last.delete(first.id) }
        await #expect(throws: TemplateRepository.Failure.notFound) { try await last.save(milk, id: first.id) }
        let readded = try await last.save(changed, id: nil)
        try queue.close()
        let reopened = try file.open()
        let ids = try await TemplateRepository(queue: reopened).list().map(\.id)
        #expect(ids == [readded.id, second.id] && readded.id != first.id)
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
