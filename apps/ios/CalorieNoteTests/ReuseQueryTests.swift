import Foundation
import GRDB
import Testing

struct ReuseQueryTests {
    private func insertLegacyRow(day: Day, queue: DatabaseQueue) async throws -> UUID {
        let id = UUID()
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO food_entries(id,record_date,portion,kcal,created_at,updated_at)
                VALUES (?,?,'500ml',300,1,1)
                """, arguments: [id.uuidString, day.iso])
        }
        return id
    }

    @Test func nameOnlySearch() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let templates = TemplateRepository(queue: queue)
        let food = FoodRepository(queue: queue)
        let query = ReuseQuery(queue: queue)
        let day = try Day("2026-05-02")
        let split = try FoodSpec(name: "牛奶", kcal: nil, category: nil)
        let template = try await templates.save(split, id: nil)
        try await queue.write { database in
            try database.execute(sql: "UPDATE food_templates SET default_portion='500ml'")
        }
        let original = try FoodSpec(name: "牛奶500ml", kcal: nil, category: nil)
        let future = try FoodSpec(name: "牛奶250ml", kcal: 500, category: .milk)
        _ = try await food.save(original.draft(on: day), id: nil)
        _ = try await food.save(future.draft(on: Day("2099-05-02")), id: nil)
        _ = try await insertLegacyRow(day: day, queue: queue)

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
        #expect(combined.templates.isEmpty && Set(combined.history) == [original, future])
        let portion = try await query.search("250ml")
        #expect(portion.templates.isEmpty && portion.history == [future])
        let percentHits = try await hits("%")
        let underscoreHits = try await hits("_")
        #expect(percentHits == 0 && underscoreHits == 0)

        let literal = try FoodSpec(name: "50%_可可", kcal: 150, category: nil)
        let yesterday = try day.adding(days: -1)
        _ = try await food.save(literal.draft(on: yesterday), id: nil)
        _ = try await food.save(literal.draft(on: yesterday), id: nil)
        let other = try FoodSpec(name: "牛奶50%_一杯", kcal: nil, category: nil)
        let second = try await templates.save(other, id: nil)
        let match = try await query.search("%_")
        #expect(match.history == [literal] && match.templates == [second])
        let ordered = try await query.search("牛奶").templates
        #expect(ordered.map(\.id) == [second.id, template.id])
        let snapshot = try await DayRepository(queue: queue, food: food).load(yesterday, today: day)
        #expect(snapshot.entries.count == 2 && snapshot.summary.known == 300)
    }

    @Test func charactersIgnorePositionAndMultiplicity() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let query = ReuseQuery(queue: queue)
        let templates = TemplateRepository(queue: queue)
        for name in ["牛奶250ml", "番茄炒饭", "咸蛋黄鸡翅", "牛奶520ml"] {
            _ = try await templates.save(FoodSpec(name: name, kcal: nil, category: nil), id: nil)
        }
        for text in ["牛奶250", "lm5牛20奶", "牛牛奶25500"] {
            #expect(try await query.search(text).templates.map(\.spec.name) == ["牛奶520ml", "牛奶250ml"])
        }
        #expect(try await query.search("鸡蛋").templates.map(\.spec.name) == ["咸蛋黄鸡翅"])
        #expect(try await query.search("牛奶mlz").templates.isEmpty)
    }

    @Test func unorderedNameCharactersAcrossBothSections() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let query = ReuseQuery(queue: queue)
        let food = FoodRepository(queue: queue)
        let day = try Day("2026-05-02")
        let dish = try FoodSpec(name: "番茄炒鸡蛋", kcal: 200, category: .meal)
        let soup = try FoodSpec(name: "番 茄 鸡蛋汤", kcal: nil, category: nil)
        let template = try await TemplateRepository(queue: queue).save(dish, id: nil)
        for item in [dish, soup, soup] { _ = try await food.save(item.draft(on: day), id: nil) }
        var other = FoodDraft.new(named: "鸡蛋", on: day)
        other.note = "番茄"
        _ = try await food.save(other, id: nil)

        for text in ["鸡蛋番茄", "番茄鸡蛋", "鸡蛋 番茄", " 番茄　 鸡蛋\t", "鸡蛋 茄 番"] {
            let matches = try await query.search(text)
            #expect(matches.templates == [template] && matches.history == [soup])
        }
        for text in ["鸡蛋 200", "鸡蛋 正餐", "番茄 蛋糕"] {
            let matches = try await query.search(text)
            #expect(matches.templates.isEmpty && matches.history.isEmpty)
        }
        let all = try await query.search("")
        #expect(try await query.search(" \t　") == all)
    }

    @Test func exactOnly() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let food = FoodRepository(queue: queue)
        let templates = TemplateRepository(queue: queue)
        let query = ReuseQuery(queue: queue)
        let day = try Day("2026-05-02")
        let milk = try FoodSpec(name: "牛奶", kcal: nil, category: nil)
        _ = try await food.save(milk.draft(on: day), id: nil)
        _ = try await food.save(milk.draft(on: day), id: nil)
        let history = try await query.search("").history
        let entries = try await queue.read { try food.entries(on: day, db: $0) }
        #expect(history.count == 1 && entries.count == 2)

        let others = try [
            FoodSpec(name: "牛 奶", kcal: nil, category: nil),
            FoodSpec(name: "牛奶250ml", kcal: nil, category: nil),
            FoodSpec(name: "牛奶", kcal: 0, category: nil),
            FoodSpec(name: "牛奶", kcal: nil, category: .milk)
        ]
        for spec in others {
            _ = try await food.save(spec.draft(on: day), id: nil)
        }
        let variants = try await query.search("").history
        #expect(variants.count == 5)
        #expect(Set(variants.map(\.historyID)).count == 5)
        #expect(Set(variants) == Set(others + [milk]))

        let saved = try await queue.read { try food.entries(on: day, db: $0) }
        let renamed = try FoodSpec(name: "苹果", kcal: nil, category: nil)
        for text in ["", "牛奶"] {
            let template = try await templates.save(milk, id: nil)
            let hidden = try await query.search(text)
            #expect(hidden.templates == [template] && Set(hidden.history) == Set(others))
            #expect(hidden.subtitle(for: template.spec) == "未分类")
            #expect(hidden.subtitle(for: others[3]) == "牛奶")
            #expect(hidden.subtitle(for: others[2]) == nil)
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
        let items = try [
            FoodSpec(name: composed, kcal: nil, category: nil),
            FoodSpec(name: decomposed, kcal: nil, category: nil),
            FoodSpec(name: composed, kcal: 0, category: nil),
            FoodSpec(name: composed, kcal: 150, category: nil),
            FoodSpec(name: composed, kcal: 150, category: .drink)
        ]
        for spec in items {
            _ = try await food.save(spec.draft(on: day), id: nil)
        }
        let history = try await ReuseQuery(queue: queue).search("").history
        #expect(history.count == 5 && Set(history.map(\.historyID)).count == 5)
        for row in history {
            let copy = try row.draft(on: day).validated()
            #expect(copy.name.map { Data($0.utf8) } == Data(row.name.utf8))
            #expect(copy.kcal == row.kcal && copy.category == row.category && copy.portion == nil)
        }
    }

    @Test func creationOrder() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let query = ReuseQuery(queue: queue)
        let day = try Day("2026-05-02")
        let apple = try FoodSpec(name: "苹果", kcal: 60, category: .fruit)
        let milk = try FoodSpec(name: "牛奶", kcal: 150, category: .milk)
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

        let id = try await insertLegacyRow(day: day, queue: queue)
        let entries = try await food.entries(on: day)
        var draft = FoodDraft(entry: try #require(entries.first { $0.id == id }))
        #expect(throws: FoodDraft.Invalid.empty) { try draft.validated() }
        let namedOnly = try await query.search("").history
        #expect(namedOnly == [milk, apple])
        draft.name = "面包"
        let saved = try await food.save(draft, id: id)
        #expect(saved.values.portion == "500ml")
        #expect(try await query.search("500ml").history.isEmpty)
        let found = try await query.search("面包")
        #expect(found.history.map(\.name) == ["面包"] && found.templates.isEmpty)
    }
}

extension ReuseQueryTests {
    @Test func hiddenAtSearchReturnsWithoutAnotherHistoryRead() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let day = try Day("2026-05-02")
        let spec = try FoodSpec(name: "牛奶", kcal: nil, category: .milk)
        _ = try await FoodRepository(queue: queue).save(spec.draft(on: day), id: nil)
        let templates = TemplateRepository(queue: queue)
        _ = try await templates.save(spec, id: nil)
        let results = try await ReuseQuery(queue: queue).search("奶")
        #expect(results.history.isEmpty && results.replacingTemplates([]).history == [spec])
        let other = try FoodSpec(name: "牛奶", kcal: nil, category: nil)
        let replacement = try await templates.save(other, id: nil)
        let visible = results.replacingTemplates([replacement])
        #expect(visible.history == [spec] && visible.subtitle(for: spec) == "牛奶")
        #expect(visible.subtitle(for: other) == "未分类")
    }
}
