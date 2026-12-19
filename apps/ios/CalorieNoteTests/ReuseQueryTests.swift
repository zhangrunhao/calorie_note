import Foundation
import GRDB
import Testing

struct ReuseQueryTests {
    @Test func combinedSearch() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let templates = TemplateRepository(queue: queue)
        let food = FoodRepository(queue: queue)
        let query = ReuseQuery(queue: queue)
        let day = try Day("2026-05-02")
        let split = try FoodSpec(name: "牛奶", portion: "500ml", kcal: nil, category: nil)
        let template = try await templates.save(split, id: nil)
        let original = try FoodSpec(name: "牛奶500ml", portion: nil, kcal: nil, category: nil)
        let future = try FoodSpec(name: "牛奶", portion: "250ml", kcal: 500, category: .milk)
        _ = try await food.save(original.draft(on: day), id: nil)
        _ = try await food.save(future.draft(on: Day("2099-05-02")), id: nil)
        var unnamed = FoodDraft(day: day)
        unnamed.portion = "500ml"
        unnamed.kcalText = "300"
        _ = try await food.save(unnamed, id: nil)

        func hits(_ text: String) async throws -> Int {
            let result = try await query.search(text)
            return result.templates.count + result.history.count
        }
        var counts = [Int]()
        for text in ["牛奶", "500ml", "牛奶500ml", "牛奶 500ml", "500"] {
            counts.append(try await hits(text))
        }
        #expect(counts == [3, 2, 2, 2, 2])
        let combined = try await query.search("牛奶 500ml")
        #expect(combined.templates == [template] && combined.history == [original])
        let portion = try await query.search("250ml")
        #expect(portion.templates.isEmpty && portion.history == [future])
        let percentHits = try await hits("%")
        let underscoreHits = try await hits("_")
        #expect(percentHits == 0 && underscoreHits == 0)

        let literal = try FoodSpec(name: "50%_可可", portion: nil, kcal: 150, category: nil)
        let yesterday = try day.adding(days: -1)
        _ = try await food.save(literal.draft(on: yesterday), id: nil)
        _ = try await food.save(literal.draft(on: yesterday), id: nil)
        let other = try FoodSpec(name: "牛奶", portion: "50%_一杯", kcal: nil, category: nil)
        let second = try await templates.save(other, id: nil)
        let match = try await query.search("%_")
        #expect(match.history == [literal] && match.templates == [second])
        let ordered = try await query.search("牛奶").templates
        #expect(ordered == [template, second])
        let snapshot = try await DayRepository(queue: queue, food: food).load(yesterday, today: day)
        #expect(snapshot.entries.count == 2 && snapshot.summary.known == 300)
    }

    @Test func exactOnly() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let templates = TemplateRepository(queue: queue)
        let query = ReuseQuery(queue: queue)
        let day = try Day("2026-05-02")
        let milk = try FoodSpec(name: "牛奶", portion: nil, kcal: nil, category: nil)
        _ = try await food.save(milk.draft(on: day), id: nil)
        _ = try await food.save(milk.draft(on: day), id: nil)
        let history = try await query.search("").history
        let entries = try await queue.read { try food.entries(on: day, db: $0) }
        #expect(history.count == 1 && entries.count == 2)

        let others = try [
            FoodSpec(name: "牛 奶", portion: nil, kcal: nil, category: nil),
            FoodSpec(name: "牛奶", portion: "250ml", kcal: nil, category: nil),
            FoodSpec(name: "牛奶", portion: nil, kcal: 0, category: nil),
            FoodSpec(name: "牛奶", portion: nil, kcal: nil, category: .milk)
        ]
        for spec in others {
            _ = try await food.save(spec.draft(on: day), id: nil)
        }
        let variants = try await query.search("").history
        #expect(variants.count == 5)
        #expect(Set(variants.map(\.historyID)).count == 5)
        #expect(Set(variants) == Set(others + [milk]))

        let saved = try await queue.read { try food.entries(on: day, db: $0) }
        let renamed = try FoodSpec(name: "苹果", portion: nil, kcal: nil, category: nil)
        for text in ["", "牛奶"] {
            let template = try await templates.save(milk, id: nil)
            let hidden = try await query.search(text)
            #expect(hidden.templates == [template] && Set(hidden.history) == Set(others))
            var visible = [hidden.history.contains(milk)]
            _ = try await templates.save(renamed, id: template.id)
            visible.append(try await query.search(text).history.contains(milk))
            _ = try await templates.save(milk, id: template.id)
            visible.append(try await query.search(text).history.contains(milk))
            try await templates.delete(template.id)
            visible.append(try await query.search(text).history.contains(milk))
            #expect(visible == [false, true, false, true])
        }
        let unchanged = try await queue.read { try food.entries(on: day, db: $0) }
        #expect(unchanged == saved)
    }

    @Test func historyRowIdentity() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let day = try Day("2026-05-02")
        let composed = "Caf\u{e9}"
        let decomposed = "Cafe\u{301}"
        for (name, portion) in [(composed, composed), (decomposed, composed), (composed, decomposed)] {
            let spec = try FoodSpec(name: name, portion: portion, kcal: nil, category: nil)
            _ = try await food.save(spec.draft(on: day), id: nil)
        }
        let history = try await ReuseQuery(queue: queue).search("").history
        #expect(history.count == 3)
        #expect(Set(history.map(\.historyID)).count == 3)
    }

    @Test func creationOrder() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let query = ReuseQuery(queue: queue)
        let day = try Day("2026-05-02")
        let apple = try FoodSpec(name: "苹果", portion: nil, kcal: 60, category: .fruit)
        let milk = try FoodSpec(name: "牛奶", portion: "250ml", kcal: 150, category: .milk)
        _ = try await FoodRepository(queue: queue, now: { 10 }).save(apple.draft(on: day), id: nil)
        let entry = try await FoodRepository(queue: queue, now: { 20 }).save(milk.draft(on: day), id: nil)
        let yesterday = try day.adding(days: -1)
        let latest = try await FoodRepository(queue: queue, now: { 30 }).save(apple.draft(on: yesterday), id: nil)
        let food = FoodRepository(queue: queue, now: { 40 })
        var edited = FoodDraft(entry: entry)
        edited.note = "只改日期和备注"
        edited.day = try day.adding(days: 1)
        _ = try await food.save(edited, id: entry.id)
        let before = try await query.search("").history.map(\.name)
        try await food.delete(latest.id)
        let after = try await query.search("").history.map(\.name)
        #expect(before == ["苹果", "牛奶"] && after == ["牛奶", "苹果"])

        var draft = FoodDraft(day: day)
        draft.kcalText = "100"
        let unnamed = try await food.save(draft, id: nil)
        let namedOnly = try await query.search("").history
        #expect(namedOnly == [milk, apple])
        draft.name = "面包"
        _ = try await food.save(draft, id: unnamed.id)
        let found = try await query.search("面包")
        #expect(found.history.map(\.name) == ["面包"] && found.templates.isEmpty)
    }
}
