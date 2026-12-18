import Foundation
import GRDB
import Testing

struct StorageTests {
    private let layout = [
        ("food_entries", "id record_date name kcal portion category_code note created_at updated_at deleted_at"),
        ("food_templates", "id name default_portion default_kcal category_code added_order "
            + "created_at updated_at deleted_at"),
        ("weight_entries", "id record_date weight_g tag_code created_at updated_at deleted_at"),
        ("daily_details", "record_date sleep_quality workout_note note target_override_kcal "
            + "calorie_stats_mode created_at updated_at"),
        ("calorie_rules", "effective_date target_kcal threshold_delta_kcal created_at updated_at"),
        ("preferences", "id default_weight_tag stats_weight_tag created_at updated_at")
    ]

    @Test func v1DomainsMatchAppInputs() throws {
        let file = TestDatabase()
        let queue = try file.open()
        try queue.write { database in
            for category in FoodCategory.allCases {
                try database.execute(sql: """
                    INSERT INTO food_entries(id, record_date, name, category_code, created_at, updated_at)
                    VALUES (?, '2024-02-29', '示例', ?, 1, 1)
                    """, arguments: [UUID().uuidString, category.rawValue])
            }
            let codes = try String.fetchSet(database, sql: "SELECT category_code FROM food_entries")
            #expect(codes == ["meal", "fruit", "snack", "drink", "party", "late_night", "extra_meal", "milk"])
            let insert = """
                INSERT INTO daily_details(record_date, calorie_stats_mode, created_at, updated_at)
                VALUES (?, ?, 1, 1)
                """
            for (index, mode) in StatsMode.allCases.enumerated() {
                try database.execute(sql: insert, arguments: ["2024-02-0\(index + 1)", mode.rawValue])
            }
            let modes = try String.fetchSet(database, sql: "SELECT calorie_stats_mode FROM daily_details")
            #expect(modes == ["auto", "include", "exclude"])
            for invalid in ["0000-01-01", "2025-02-29", "2024-02-3"] {
                #expect(throws: DatabaseError.self) {
                    try database.execute(sql: insert, arguments: [invalid, "auto"])
                }
                #expect(throws: DatabaseError.self) {
                    try database.execute(sql: "INSERT INTO calorie_rules VALUES (?, NULL, 300, 1, 1)",
                                         arguments: [invalid])
                }
            }
        }
    }

    @Test func uniqueOnlyWhenActive() throws {
        let file = TestDatabase()
        let queue = try file.open()
        try queue.write { database in
            let tables = try String.fetchSet(database, sql: "SELECT name FROM sqlite_schema WHERE type='table'")
            try #require(tables.contains("food_templates") && tables.contains("weight_entries"))
            func template(_ order: Int, _ kcal: Int?) throws {
                try database.execute(sql: """
                    INSERT INTO food_templates(id,name,added_order,default_kcal,created_at,updated_at)
                    VALUES (?, '测试', ?, ?, 1, 1)
                    """, arguments: [UUID().uuidString, order, kcal])
            }
            try template(1, nil)
            #expect(throws: DatabaseError.self) { try template(2, nil) }
            #expect(throws: DatabaseError.self) { try template(1, 0) }
            try template(2, 0)
            try database.execute(sql: "UPDATE food_templates SET deleted_at=2 WHERE added_order=1")
            try template(1, nil)

            func weigh(_ tag: String?, day: String = "2024-02-29") throws {
                try database.execute(sql: """
                    INSERT INTO weight_entries(id,record_date,tag_code,weight_g,created_at,updated_at)
                    VALUES (?, ?, ?, 61000, 1, 1)
                    """, arguments: [UUID().uuidString, day, tag])
            }
            try weigh("morning")
            #expect(throws: DatabaseError.self) { try weigh("morning") }
            try weigh("night")
            try weigh(nil)
            try weigh(nil)
            let count = try Int.fetchOne(database, sql: "SELECT count(*) FROM weight_entries")
            #expect(count == 4)
            try weigh("morning", day: "2024-03-01")
            try database.execute(sql: "UPDATE weight_entries SET deleted_at=2 WHERE tag_code='night'")
            try weigh("night")
        }
    }

    @Test func migrationRollsBack() throws {
        enum Injection: Error { case stop }
        let file = TestDatabase()
        let directory = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        var initial = DatabaseMigrator()
        initial.registerMigration("v1") { database in
            try Migrations.createV1(database)
            let tables = try String.fetchSet(database, sql: "SELECT name FROM sqlite_schema WHERE type='table'")
            try #require(tables.contains("preferences"))
            let preferenceCount = try Int.fetchOne(database, sql: "SELECT count(*) FROM preferences")
            #expect(preferenceCount == 1)
            throw Injection.stop
        }
        #expect(throws: Injection.stop) { try initial.migrate(queue) }
        let remaining = try queue.read { database in
            try String.fetchSet(database, sql: "SELECT name FROM sqlite_schema WHERE type='table'")
        }
        #expect(remaining.isDisjoint(with: layout.map(\.0)))
        var upgrade = Migrations.make()
        try upgrade.migrate(queue)
        try queue.write { try $0.execute(sql: "UPDATE preferences SET default_weight_tag='night'") }
        upgrade.registerMigration("failing-upgrade") { database in
            try database.execute(sql: "DELETE FROM preferences")
            throw Injection.stop
        }
        #expect(throws: Injection.stop) { try upgrade.migrate(queue) }
        let preserved = try queue.read { try String.fetchAll($0, sql: "SELECT default_weight_tag FROM preferences") }
        #expect(preserved == ["night"])
    }

    @Test func freshAndReopen() throws {
        let file = TestDatabase()
        let queue = try file.open()
        try queue.write { database in
            let tables = try String.fetchSet(database, sql: """
                SELECT name FROM sqlite_schema WHERE type='table'
                AND name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations'
                """)
            try #require(tables == Set(layout.map(\.0)))
            for (table, fields) in layout {
                let columns = fields.components(separatedBy: " ")
                let names = try database.columns(in: table).map(\.name)
                let primaryKey = try database.primaryKey(table).columns
                #expect(names == columns)
                #expect(primaryKey == [columns[0]])
                let count = try Int.fetchOne(database, sql: "SELECT count(*) FROM \(table)")
                #expect(count == (table == "preferences" ? 1 : 0))
            }
            let tags = try String.fetchOne(database, sql: """
                SELECT default_weight_tag || ':' || stats_weight_tag FROM preferences WHERE id = 1
                """)
            #expect(tags == "morning:morning")
            let indexes = try String.fetchSet(database, sql: """
                SELECT name FROM sqlite_schema WHERE type='index' AND sql IS NOT NULL
                """)
            #expect(indexes == ["food_day", "food_history", "template_order", "template_key", "weight_tag"])
            try database.execute(sql: "UPDATE preferences SET default_weight_tag='night'")
        }
        try queue.close()
        let reopened = try file.open()
        try reopened.read { database in
            let defaults = try String.fetchAll(database, sql: "SELECT default_weight_tag FROM preferences")
            #expect(defaults == ["night"])
        }
    }
}
