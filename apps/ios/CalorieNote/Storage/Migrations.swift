import Foundation
import GRDB

enum Migrations {
    enum Failure: Error { case untaggedWeights }

    static func make() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1", migrate: createV1)
        migrator.registerMigration("v2", migrate: requireWeightTags)
        migrator.registerMigration("v3") { database in
            try database.execute(sql: """
                CREATE TABLE restore_state (
                    id INTEGER PRIMARY KEY CHECK(id = 1),
                    file_id TEXT
                ) STRICT;
                INSERT INTO restore_state VALUES (1, NULL);
                """)
        }
        migrator.registerMigration("v4", migrate: allowDailyWeight)
        migrator.registerMigration("v5", migrate: unifyDailyMetrics)
        return migrator
    }

    private static func unifyDailyMetrics(_ database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE weight_entries_v5 (
                id TEXT PRIMARY KEY NOT NULL,
                record_date \(recordDay),
                weight_g INTEGER NOT NULL CHECK(weight_g > 0 AND weight_g % 10 = 0),
                tag_code TEXT CHECK(tag_code IS NULL OR tag_code='morning'),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER
            ) STRICT;
            INSERT INTO weight_entries_v5
                SELECT id,record_date,weight_g,tag_code,created_at,updated_at,deleted_at FROM weight_entries
                WHERE tag_code IS NULL OR tag_code='morning';
            DROP TABLE weight_entries;
            ALTER TABLE weight_entries_v5 RENAME TO weight_entries;
            CREATE UNIQUE INDEX weight_day ON weight_entries(record_date) WHERE deleted_at IS NULL;

            CREATE TABLE daily_details_v5 (
                record_date \(recordDay) PRIMARY KEY,
                sleep_quality INTEGER CHECK(sleep_quality BETWEEN 1 AND 5),
                workout_note TEXT,
                note TEXT,
                target_override_kcal INTEGER CHECK(target_override_kcal > 0),
                calorie_stats_mode TEXT NOT NULL DEFAULT 'auto' CHECK(calorie_stats_mode IN ('auto','exclude')),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            ) STRICT;
            INSERT INTO daily_details_v5
                SELECT record_date,sleep_quality,workout_note,note,target_override_kcal,'auto',created_at,updated_at
                FROM daily_details;
            DROP TABLE daily_details;
            ALTER TABLE daily_details_v5 RENAME TO daily_details;
            """)
    }

    private static func allowDailyWeight(_ database: Database) throws {
        // A daily value occupies both slots. A UNIQUE(date, tag) alone admits multiple NULLs.
        try database.execute(sql: """
            CREATE TABLE weight_entries_v4 (
                id TEXT PRIMARY KEY NOT NULL,
                record_date \(recordDay),
                weight_g INTEGER NOT NULL CHECK(weight_g > 0 AND weight_g % 10 = 0),
                tag_code TEXT CHECK(tag_code IN ('morning','night')),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER
            ) STRICT;
            INSERT INTO weight_entries_v4(id,record_date,weight_g,tag_code,created_at,updated_at,deleted_at)
                SELECT id,record_date,weight_g,tag_code,created_at,updated_at,deleted_at FROM weight_entries;
            DROP TABLE weight_entries;
            ALTER TABLE weight_entries_v4 RENAME TO weight_entries;
            CREATE UNIQUE INDEX weight_morning ON weight_entries(record_date)
                WHERE deleted_at IS NULL AND (tag_code IS NULL OR tag_code='morning');
            CREATE UNIQUE INDEX weight_night ON weight_entries(record_date)
                WHERE deleted_at IS NULL AND (tag_code IS NULL OR tag_code='night');
            """)
    }

    private static func requireWeightTags(_ database: Database) throws {
        // There is no reliable way to infer a missing tag. Leave the v1 database intact.
        let hasUntagged = "SELECT EXISTS(SELECT 1 FROM weight_entries WHERE tag_code IS NULL)"
        if try Bool.fetchOne(database, sql: hasUntagged) == true {
            throw Failure.untaggedWeights
        }
        try database.execute(sql: """
            CREATE TABLE weight_entries_v2 (
                id TEXT PRIMARY KEY NOT NULL,
                record_date \(recordDay),
                weight_g INTEGER NOT NULL CHECK(weight_g > 0 AND weight_g % 10 = 0),
                tag_code TEXT NOT NULL CHECK(tag_code IN ('morning','night')),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER
            ) STRICT;
            INSERT INTO weight_entries_v2(id,record_date,weight_g,tag_code,created_at,updated_at,deleted_at)
                SELECT id,record_date,weight_g,tag_code,created_at,updated_at,deleted_at FROM weight_entries;
            DROP TABLE weight_entries;
            ALTER TABLE weight_entries_v2 RENAME TO weight_entries;
            CREATE UNIQUE INDEX weight_tag ON weight_entries(record_date, tag_code) WHERE deleted_at IS NULL;
            """)
    }

    static func createV1(_ database: Database) throws {
        try createFoodTables(database)
        try createDailyTables(database)
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        try database.execute(sql: "INSERT INTO preferences(id, created_at, updated_at) VALUES (1, ?, ?)",
                             arguments: [timestamp, timestamp])
    }

    // SQLite accepts year zero, unlike the app's civil dates.
    private static let recordDay = """
        TEXT NOT NULL CHECK(record_date >= '0001-01-01' AND record_date IS date(record_date, '+0 days'))
        """

    private static func createFoodTables(_ database: Database) throws {
        // Keep v1 independent of later changes to the app's enums.
        let categories = "('meal','fruit','snack','drink','party','late_night','extra_meal','milk')"
        try database.execute(sql: """
            CREATE TABLE food_entries (
                id TEXT PRIMARY KEY NOT NULL,
                record_date \(recordDay),
                name TEXT CHECK(length(trim(name)) > 0),
                kcal INTEGER CHECK(kcal >= 0),
                portion TEXT,
                category_code TEXT CHECK(category_code IN \(categories)),
                note TEXT,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER,
                CHECK(name IS NOT NULL OR kcal IS NOT NULL)
            ) STRICT;
            CREATE INDEX food_day ON food_entries(record_date, created_at DESC, id DESC)
                WHERE deleted_at IS NULL;
            CREATE INDEX food_history ON food_entries(name, portion, kcal, category_code)
                WHERE deleted_at IS NULL AND name IS NOT NULL;

            CREATE TABLE food_templates (
                id TEXT PRIMARY KEY NOT NULL,
                name TEXT NOT NULL CHECK(length(trim(name)) > 0),
                default_portion TEXT CHECK(length(trim(default_portion)) > 0),
                default_kcal INTEGER CHECK(default_kcal >= 0),
                category_code TEXT CHECK(category_code IN \(categories)),
                added_order INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER
            ) STRICT;
            CREATE UNIQUE INDEX template_order ON food_templates(added_order) WHERE deleted_at IS NULL;
            CREATE UNIQUE INDEX template_key ON food_templates(
                name, ifnull(default_portion, ''), ifnull(default_kcal, -1), ifnull(category_code, '')
            ) WHERE deleted_at IS NULL;
            """)
    }

    private static func createDailyTables(_ database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE weight_entries (
                id TEXT PRIMARY KEY NOT NULL,
                record_date \(recordDay),
                weight_g INTEGER NOT NULL CHECK(weight_g > 0 AND weight_g % 10 = 0),
                tag_code TEXT CHECK(tag_code IN ('morning','night')),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER
            ) STRICT;
            CREATE UNIQUE INDEX weight_tag ON weight_entries(record_date, tag_code)
                WHERE deleted_at IS NULL AND tag_code IS NOT NULL;

            CREATE TABLE daily_details (
                record_date \(recordDay) PRIMARY KEY,
                sleep_quality INTEGER CHECK(sleep_quality BETWEEN 1 AND 5),
                workout_note TEXT,
                note TEXT,
                target_override_kcal INTEGER CHECK(target_override_kcal > 0),
                calorie_stats_mode TEXT NOT NULL DEFAULT 'auto'
                    CHECK(calorie_stats_mode IN ('auto','include','exclude')),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            ) STRICT;
            CREATE TABLE calorie_rules (
                effective_date TEXT PRIMARY KEY NOT NULL
                    CHECK(effective_date >= '0001-01-01' AND effective_date IS date(effective_date, '+0 days')),
                target_kcal INTEGER CHECK(target_kcal > 0),
                threshold_delta_kcal INTEGER NOT NULL CHECK(threshold_delta_kcal > 0),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            ) STRICT;
            CREATE TABLE preferences (
                id INTEGER PRIMARY KEY CHECK(id = 1),
                default_weight_tag TEXT NOT NULL DEFAULT 'morning' CHECK(default_weight_tag IN ('morning','night')),
                stats_weight_tag TEXT NOT NULL DEFAULT 'morning' CHECK(stats_weight_tag IN ('morning','night')),
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            ) STRICT;
            """)
    }
}
