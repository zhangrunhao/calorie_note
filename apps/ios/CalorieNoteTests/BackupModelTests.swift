import Foundation
import GRDB
import Testing

@MainActor
struct BackupModelTests {
    private let database = TestDatabase()

    @Test func summaryBounds() async throws {
        let queue = try database.open()
        func summary() async throws -> BackupSummary {
            try await queue.read { try BackupCodec.capture($0, createdAt: 0).summary }
        }
        let empty = try await summary()
        #expect(empty.range == nil && empty.isEmpty)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO calorie_rules VALUES ('2020-01-01',NULL,400,1,1);
                INSERT INTO food_templates VALUES
                    ('A0000000-0000-4000-8000-000000000001','A',NULL,0,NULL,3,1,1,NULL);
                """)
        }
        let settings = try await summary()
        #expect(settings.range == nil && !settings.isEmpty && settings.templates == 1 && settings.rules == 1)
        let early = try Day("2026-11-01")
        let late = try Day("2027-01-01")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await days.apply(.note("only note"), on: late)
        #expect(try await summary().range == late.iso...late.iso)
        try await days.apply(.mode(.exclude), on: early)
        try await queue.write { database in
            try database.execute(sql: """
                INSERT INTO daily_details(record_date,target_override_kcal,created_at,updated_at)
                VALUES ('2026-11-05',500,1,1)
                """)
        }
        let details = try await summary()
        #expect(details.range == early.iso...late.iso && details.details == 3)
        try await queue.write { database in
            try BackupCodec.clear(database)
            try database.execute(sql: "INSERT INTO preferences(id,created_at,updated_at) VALUES (1,1,1)")
        }
        _ = try await WeightRepository(queue: queue).save(day: late, grams: 50000, expected: nil)
        let weight = try await summary()
        #expect(weight.range == late.iso...late.iso && weight.weights == 1)
        let sample = try LedgerBackup.decode(BackupFixture.data()).summary
        #expect(sample.range == "2026-12-07"..."2026-12-09" && sample.entries == 4 && sample.weights == 1)
        #expect(sample.details == 3 && sample.rules == 3 && sample.templates == 2)
    }

    @Test func staleCapture() async throws {
        let queue = try database.open()
        try await queue.write(BackupFixture.seed)
        let model = BackupModel {
            try await queue.read { try BackupCodec.capture($0, createdAt: 1_797_595_200_000) }
        }
        await model.load()
        let old = try #require(model.summary)
        try await queue.write { try $0.execute(sql: "UPDATE daily_details SET note='替换' WHERE note IS NOT NULL") }
        #expect(await model.beginExport() == nil)
        #expect(model.message?.contains("重新核对") == true && model.summary == old)
        let file = await model.beginExport()
        let saved = try #require(file)
        #expect(try LedgerBackup.decode(saved.data).summary == old)
        #expect(try #require(String(data: saved.data, encoding: .utf8)).contains("替换"))
        #expect(saved.filename.hasPrefix("calorie-note-backup_2026-12-") && saved.filename.hasSuffix(".json"))
        #expect(await model.beginExport() == nil)
    }

    @Test func noExportDuringWrite() async throws {
        let queue = try database.open()
        let writes = LedgerWrites()
        let model = BackupModel(writes: writes) { try await BackupCodec.snapshot(queue) }
        await model.load()
        try #require(writes.reserve())
        #expect(!model.canExport)
        #expect(await model.beginExport() == nil)
        writes.finish()
        #expect(await model.beginExport() != nil)
    }

    @Test func writeCompletesDuringRecheck() async throws {
        let queue = try database.open()
        let writes = LedgerWrites()
        var captures = 0
        let model = BackupModel(writes: writes) {
            let snapshot = try await BackupCodec.snapshot(queue)
            captures += 1
            if captures == 2 {
                try #require(writes.reserve())
                defer { writes.finish() }
                try await queue.write(BackupFixture.seed)
            }
            return snapshot
        }
        await model.load()
        #expect(await model.beginExport() == nil)
        #expect(model.message?.contains("重新核对") == true && model.summary?.entries == 4)
        #expect(await model.beginExport() != nil)
    }

    @Test func saveOutcomes() async throws {
        let queue = try database.open()
        let model = BackupModel { try await BackupCodec.snapshot(queue) }
        await model.load()
        #expect(await model.beginExport() != nil)
        model.finish(.cancelled)
        #expect(!model.busy && model.message == nil)
        #expect(await model.beginExport() != nil)
        model.finish(.failed)
        #expect(model.message?.contains("失败") == true)
        #expect(await model.beginExport() != nil)
        model.finish(.saved)
        #expect(model.message?.contains("已保存") == true)
    }
}
