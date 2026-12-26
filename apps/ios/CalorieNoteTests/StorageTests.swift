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

    @Test func domainsMatchAppInputs() throws {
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
            #expect(modes == ["auto", "exclude"])
            #expect(throws: DatabaseError.self) {
                try database.execute(sql: insert, arguments: ["2024-02-10", "include"])
            }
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
            #expect(throws: DatabaseError.self) { try weigh("night", day: "2024-03-01") }
            #expect(throws: DatabaseError.self) { try weigh(nil) }
            #expect(throws: DatabaseError.self) { try weigh("other", day: "2024-03-01") }
            #expect(throws: DatabaseError.self) {
                try database.execute(sql: """
                    INSERT INTO weight_entries(id,record_date,weight_g,created_at,updated_at)
                    VALUES ('missing', '2024-02-29', 61000, 1, 1)
                    """)
            }
            let count = try Int.fetchOne(database, sql: "SELECT count(*) FROM weight_entries")
            #expect(count == 1)
            try weigh("morning", day: "2024-03-01")
            try database.execute(sql: "UPDATE weight_entries SET deleted_at=2 WHERE tag_code='morning'")
            try weigh(nil)
        }
    }

    @Test(arguments: [nil, "morning"] as [String?], [nil, "morning"] as [String?])
    func dailyWeightSlots(first: String?, second: String?) throws {
        let file = TestDatabase()
        let queue = try file.open()
        try queue.write { database in
            func add(_ id: String, _ tag: String?, date: String = "2026-12-18", deleted: Int? = nil) throws {
                try database.execute(sql: "INSERT INTO weight_entries VALUES (?,?,61000,?,1,1,?)",
                                     arguments: [id, date, tag, deleted])
            }
            try add("first", first)
            #expect(throws: DatabaseError.self) { try add("duplicate", second) }
            try add("different", second, date: "2026-12-19")
            #expect(throws: DatabaseError.self) {
                try database.execute(sql: "UPDATE weight_entries SET record_date='2026-12-18' WHERE id='different'")
            }
            try add("removed", second, deleted: 2)
            #expect(throws: DatabaseError.self) {
                try database.execute(sql: "UPDATE weight_entries SET deleted_at=NULL WHERE id='removed'")
            }
            try database.execute(sql: "UPDATE weight_entries SET deleted_at=3 WHERE id='first'")
            try database.execute(sql: "UPDATE weight_entries SET deleted_at=NULL WHERE id='removed'")
        }
    }
}

extension StorageTests {
    @Test(arguments: [false, true])
    func upgradeWeights(hasUntagged: Bool) throws {
        let file = TestDatabase()
        let directory = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(queue, upTo: "v1")
        try queue.write { database in
            try database.execute(sql: """
                UPDATE preferences SET default_weight_tag='night';
                INSERT INTO food_entries(id,record_date,kcal,created_at,updated_at) VALUES ('a','2024-03-01',100,1,1);
                INSERT INTO food_templates(id,name,added_order,created_at,updated_at) VALUES ('b','样本',1,1,1);
                INSERT INTO calorie_rules VALUES ('2024-03-01',2000,400,1,1);
                INSERT INTO daily_details(record_date,note,created_at,updated_at) VALUES ('2024-03-01','样本',1,1);
                INSERT INTO weight_entries VALUES ('c','2024-03-01',61000,'morning',1,2,NULL),
                    ('d','2024-03-01',62000,'night',2,3,NULL), ('e','2024-03-01',62000,'night',2,3,4);
                """)
            if hasUntagged {
                try database.execute(sql: "INSERT INTO weight_entries VALUES ('f','2024-03-01',61000,NULL,1,1,NULL)")
            }
        }
        let before = try queue.read { try Row.fetchAll($0, sql: "SELECT * FROM weight_entries ORDER BY id") }
        if hasUntagged {
            #expect(throws: Migrations.Failure.untaggedWeights) { try Migrations.make().migrate(queue, upTo: "v2") }
        } else {
            try Migrations.make().migrate(queue, upTo: "v2")
        }
        try queue.close()
        let reopened = try DatabaseQueue(path: file.url.path)
        try reopened.read { database in
            let column = try #require(try database.columns(in: "weight_entries").first { $0.name == "tag_code" })
            #expect(column.isNotNull != hasUntagged)
            #expect(try Row.fetchAll(database, sql: "SELECT * FROM weight_entries ORDER BY id") == before)
            #expect(try String.fetchOne(database, sql: "SELECT default_weight_tag FROM preferences") == "night")
            #expect(try Int.fetchOne(database, sql: "SELECT kcal FROM food_entries") == 100)
            #expect(try String.fetchOne(database, sql: "SELECT name FROM food_templates") == "样本")
            #expect(try Int.fetchOne(database, sql: "SELECT target_kcal FROM calorie_rules") == 2000)
            #expect(try String.fetchOne(database, sql: "SELECT note FROM daily_details") == "样本")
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

    @Test func upgradeFromV2() throws {
        let file = TestDatabase()
        let directory = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(queue, upTo: "v2")
        try queue.write(BackupFixture.seedLegacy)
        let before = try queue.read { try rows($0) }
        let expected = try queue.read { try rows($0, convertingLegacy: true) }
        try queue.write { try $0.execute(sql: "CREATE VIEW restore_state AS SELECT 1 AS id") }
        try queue.close()
        #expect(throws: UpgradeFailure.migration) { try file.open() }
        let failed = try DatabaseQueue(path: file.url.path)
        try failed.write { database in
            #expect(try rows(database) == before)
            #expect(try String.fetchSet(database, sql: "SELECT identifier FROM grdb_migrations") == ["v1", "v2"])
            try database.execute(sql: "DROP VIEW restore_state")
        }
        try failed.close()
        try file.open().close()
        let reopened = try file.open()
        try reopened.read { database throws in
            #expect(try rows(database) == expected)
            let versions = try String.fetchSet(database, sql: "SELECT identifier FROM grdb_migrations")
            #expect(versions == ["v1", "v2", "v3", "v4", "v5"])
            #expect(try Int.fetchOne(database, sql: "SELECT id FROM restore_state WHERE file_id IS NULL") == 1)
        }
    }

    @Test func upgradeFromV3() throws {
        let file = TestDatabase()
        let directory = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(queue, upTo: "v3")
        let reference = UUID()
        try queue.write { database in
            try BackupFixture.seedLegacy(database)
            try SafetyCopy.reference(reference, in: database)
            try database.execute(sql: "CREATE INDEX weight_night ON food_entries(name)")
        }
        let before = try queue.read { try rows($0) }
        let expected = try queue.read { try rows($0, convertingLegacy: true) }
        #expect(throws: DatabaseError.self) { try Migrations.make().migrate(queue) }
        try queue.write { database in
            #expect(try rows(database) == before)
            #expect(try SafetyCopy.reference(database) == reference.uuidString)
            #expect(try String.fetchSet(database, sql: "SELECT identifier FROM grdb_migrations") == ["v1", "v2", "v3"])
            try database.execute(sql: "DROP INDEX weight_night")
        }
        try queue.close()
        try file.open().close()
        let upgraded = try file.open()
        try upgraded.write { database in
            #expect(try rows(database) == expected)
            #expect(try SafetyCopy.reference(database) == reference.uuidString)
            try database.execute(sql: "INSERT INTO weight_entries VALUES ('new','2026-12-18',61000,NULL,1,1,NULL)")
            #expect(throws: DatabaseError.self) {
                try database.execute(sql: "INSERT INTO weight_entries VALUES ('b','2026-12-18',61000,NULL,1,1,NULL)")
            }
        }
    }

    private func rows(_ database: Database, convertingLegacy: Bool = false) throws -> [[Row]] {
        try layout.map { table, fields in
            var columns = fields.replacingOccurrences(of: " ", with: ",")
            var filter = ""
            if convertingLegacy && table == "weight_entries" {
                filter = "WHERE coalesce(tag_code,'') != 'night'"
            }
            if convertingLegacy && table == "daily_details" {
                columns = columns.replacingOccurrences(of: "calorie_stats_mode", with: "'auto' AS calorie_stats_mode")
            }
            return try Row.fetchAll(database, sql: "SELECT \(columns) FROM \(table) \(filter) ORDER BY 1")
        }
    }

    @Test func upgradeFromV4RollsBackThenRunsOnce() throws {
        let file = TestDatabase()
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: file.url.path)
        try Migrations.make().migrate(queue, upTo: "v4")
        let reference = UUID()
        try queue.write { database in
            try BackupFixture.seedLegacy(database)
            try BackupFixture.addDailyWeight(database)
            try SafetyCopy.reference(reference, in: database)
            try database.execute(sql: """
                INSERT INTO weight_entries VALUES
                  ('C0000000-0000-4000-8000-000000000004','2026-12-09',61000,'night',9,10,NULL),
                  ('C0000000-0000-4000-8000-000000000005','2026-12-10',62000,'morning',10,11,NULL),
                  ('C0000000-0000-4000-8000-000000000006','2026-12-10',63000,NULL,10,11,12);
                CREATE TABLE daily_details_v5 (block INTEGER);
                """)
        }
        let before = try queue.read { try rows($0) }
        let expected = try queue.read { try rows($0, convertingLegacy: true) }
        let schema = "SELECT name,sql FROM sqlite_schema ORDER BY name"
        let original = try queue.read { try Row.fetchAll($0, sql: schema) }
        #expect(throws: DatabaseError.self) { try Migrations.make().migrate(queue) }
        try queue.close()
        let failed = try DatabaseQueue(path: file.url.path)
        try failed.write { database in
            #expect(try rows(database) == before)
            #expect(try Row.fetchAll(database, sql: schema) == original)
            #expect(try SafetyCopy.reference(database) == reference.uuidString)
            let versions = try String.fetchSet(database, sql: "SELECT identifier FROM grdb_migrations")
            #expect(versions == ["v1", "v2", "v3", "v4"])
            try database.execute(sql: "DROP TABLE daily_details_v5")
        }
        try failed.close()
        let upgraded = try file.open()
        try upgraded.write { database in
            #expect(try rows(database) == expected)
            #expect(try SafetyCopy.reference(database) == reference.uuidString)
            try database.execute(sql: "UPDATE daily_details SET calorie_stats_mode='exclude'")
        }
        try upgraded.close()
        try file.open().read { database in
            let modes = try String.fetchAll(database, sql: "SELECT calorie_stats_mode FROM daily_details")
            #expect(modes == ["exclude", "exclude", "exclude"])
            #expect(try SafetyCopy.reference(database) == reference.uuidString)
        }
    }

    @Test func freshAndReopen() throws {
        let file = TestDatabase()
        let queue = try file.open()
        try queue.write { database in
            let tables = try String.fetchSet(database, sql: """
                SELECT name FROM sqlite_schema WHERE type='table'
                AND name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations'
                """)
            try #require(tables == Set(layout.map(\.0) + ["restore_state"]))
            #expect(try database.columns(in: "restore_state").map(\.name) == ["id", "file_id"])
            #expect(try database.primaryKey("restore_state").columns == ["id"])
            #expect(try Int.fetchAll(database, sql: "SELECT id FROM restore_state WHERE file_id IS NULL") == [1])
            #expect(throws: DatabaseError.self) {
                try database.execute(sql: "INSERT INTO restore_state VALUES (2,NULL)")
            }
            #expect(layout.reduce(0) { $0 + $1.1.split(separator: " ").count } == 44)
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
            #expect(indexes == ["food_day", "food_history", "template_order", "template_key",
                                "weight_day"])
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
