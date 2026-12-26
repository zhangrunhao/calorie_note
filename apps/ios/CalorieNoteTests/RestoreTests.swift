import Foundation
import GRDB
import Testing

struct RestoreTests {
    private let file = TestDatabase()
    var external: URL { file.url.deletingLastPathComponent().appending(path: "renamed.json") }
    private var copies: SafetyCopy { SafetyCopy(ledger: file.url) }

    func setup() async throws -> DatabaseQueue {
        let queue = try file.open()
        try await queue.write(BackupFixture.seed)
        try await queue.write { try $0.execute(sql: "UPDATE food_entries SET kcal=777 WHERE kcal=600") }
        try BackupFixture.data().write(to: external)
        return queue
    }

    func snapshot(_ queue: DatabaseQueue) async throws -> LedgerBackup {
        try await queue.read { try BackupCodec.capture($0, createdAt: 1) }
    }

    func reopen(_ queue: DatabaseQueue, live: LedgerBackup, safety: LedgerBackup?,
                reference: String?) async throws -> DatabaseQueue {
        try queue.close()
        let next = try file.open()
        let value = try await snapshot(next)
        #expect(value.sameLedger(as: live))
        let actual = try await next.read(SafetyCopy.reference)
        #expect(actual == reference)
        let folder = StoreLocation.safetyDirectory(for: file.url)
        let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        if let safety, let actual {
            #expect(try copies.load(actual).sameLedger(as: safety))
            #expect(files == [actual])
        } else {
            #expect(safety == nil && actual == nil && (files ?? []).isEmpty)
        }
        return next
    }

    @Test func dailyWeightRollback() async throws {
        let queue = try await setup()
        let original = try await snapshot(queue)
        try await queue.write(BackupFixture.addDailyWeight)
        try await queue.write { try $0.execute(sql: "UPDATE daily_details SET calorie_stats_mode='exclude'") }
        let withDaily = try await snapshot(queue)
        let data = try withDaily.encoded()
        try data.write(to: external)
        try await queue.write { try $0.execute(sql: "DELETE FROM weight_entries WHERE tag_code IS NULL") }
        try await queue.write { try $0.execute(sql: "UPDATE daily_details SET calorie_stats_mode='auto'") }
        let service = RestoreService(queue: queue)
        try await service.replace(with: service.prepare(.file(external)))
        let reference = try #require(try await queue.read(SafetyCopy.reference))
        let next = try await reopen(queue, live: withDaily, safety: original, reference: reference)
        let undo = RestoreService(queue: next)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var weights = try #require(json["weights"] as? [[String: Any]])
        let index = try #require(weights.firstIndex { $0["tagCode"] is NSNull })
        weights[index]["recordDate"] = "2026-12-07"
        json["weights"] = weights
        try JSONSerialization.data(withJSONObject: json).write(to: external)
        await #expect(throws: RestoreFailure.invalid) { try await undo.prepare(.file(external)) }
        #expect(try await snapshot(next).sameLedger(as: withDaily))
        #expect(try await next.read(SafetyCopy.reference) == reference)
        try await undo.replace(with: undo.prepare(.safety))
        let second = try #require(try await next.read(SafetyCopy.reference))
        let final = try await reopen(next, live: original, safety: withDaily, reference: second)
        let redo = RestoreService(queue: final)
        try await redo.replace(with: redo.prepare(.safety))
        #expect(try await snapshot(final).sameLedger(as: withDaily))
    }

    @Test func prepareIsReadOnly() async throws {
        let queue = try await setup()
        let original = try await snapshot(queue)
        let service = RestoreService(queue: queue)
        let preview = try await service.prepare(.file(external))
        #expect(preview.current.sameLedger(as: original))
        #expect(try preview.target == LedgerBackup.decode(BackupFixture.data()))
        #expect(!preview.rollback && preview.reference == nil && preview.sourceVersion == .version1)
        #expect(try Data(contentsOf: external) == BackupFixture.data())
        #expect(!FileManager.default.fileExists(atPath: StoreLocation.safetyDirectory(for: file.url).path))
        #expect(await service.available() == nil)
        await #expect(throws: RestoreFailure.unavailable) { try await service.prepare(.safety) }
        let review = """
        {"type":"calorie-note.review","version":2,"from":"2026-12-18","to":"2026-12-18",
         "days":[{"date":"2026-12-18","entries":[],"weights":[],"sleepQuality":null,"workoutNote":null,
                  "note":null,"totalKcal":null,"unknownCount":0,"targetKcal":null,"thresholdDeltaKcal":null,
                  "grade":null,"mode":"auto","included":false}],
         "weeks":[{"from":"2026-12-18","to":"2026-12-18","includedDays":0,"averageKcal":null}],
         "months":[{"from":"2026-12-18","to":"2026-12-18","includedDays":0,"averageKcal":null}]}
        """
        for invalid in [Data(review.utf8), Data(), try BackupFixture.invalidDay()] {
            try invalid.write(to: external)
            await #expect(throws: RestoreFailure.invalid) { try await service.prepare(.file(external)) }
        }
        try FileManager.default.removeItem(at: external)
        await #expect(throws: RestoreFailure.selection) { try await service.prepare(.file(external)) }
        _ = try await reopen(queue, live: original, safety: nil, reference: nil)
    }

    @Test func immutablePreviewAndStaleLedger() async throws {
        let queue = try await setup()
        let service = RestoreService(queue: queue)
        let preview = try await service.prepare(.file(external))
        try await queue.write { try $0.execute(sql: "UPDATE daily_details SET note='改' WHERE note IS NOT NULL") }
        let changed = try await snapshot(queue)
        #expect(changed.summary == preview.current.summary)
        await #expect(throws: RestoreFailure.changed) { try await service.replace(with: preview) }
        let reopened = try await reopen(queue, live: changed, safety: nil, reference: nil)
        let next = RestoreService(queue: reopened)
        let verified = try await next.prepare(.file(external))
        try Data().write(to: external)
        try await next.replace(with: verified)
        await #expect(throws: RestoreFailure.changed) { try await next.replace(with: verified) }
        let newID = try #require(try await reopened.read(SafetyCopy.reference))
        let after = try await reopen(reopened, live: preview.target, safety: changed, reference: newID)
        try await after.read { database in
            for table in ["food_entries", "food_templates", "weight_entries"] {
                let sql = "SELECT count(*) FROM \(table) WHERE deleted_at IS NOT NULL"
                let count = try Int.fetchOne(database, sql: sql)
                #expect(count == 0)
            }
        }
    }
}

extension RestoreTests {
    private struct Fault: Error {}
    enum Interruption: CaseIterable { case space, corrupt, protected, cleared, insertion, mismatch, referenced, commit }

    private func keepPrevious(_ queue: DatabaseQueue) async throws -> (String, LedgerBackup) {
        let original = try await snapshot(queue)
        var tables = original.tables
        tables[.rules] = []
        let previous = try LedgerBackup(createdAt: 234, tables: tables)
        let identifier = UUID()
        try copies.create(previous, id: identifier)
        try await queue.write { try SafetyCopy.reference(identifier, in: $0) }
        return (identifier.uuidString, previous)
    }

    @Test(arguments: Interruption.allCases)
    func failureLeavesOriginal(_ fault: Interruption) async throws {
        let queue = try await setup()
        let (reference, previous) = try await keepPrevious(queue)
        let original = try await snapshot(queue)
        var service = RestoreService(queue: queue)
        let preview = try await service.prepare(.file(external))
        switch fault {
        case .space: service.copies.write = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        case .corrupt: service.copies.read = { _ in Data() }
        case .protected: service.checkpoint = { if $0 == .protected { throw Fault() } }
        case .cleared: service.checkpoint = { if $0 == .cleared { throw Fault() } }
        case .referenced: service.checkpoint = { if $0 == .referenced { throw Fault() } }
        case .insertion, .mismatch, .commit: try await installFault(fault, queue: queue)
        }
        let expected: RestoreFailure = fault == .space || fault == .corrupt ? .protection : .replacement
        await #expect(throws: expected) { try await service.replace(with: preview) }
        let reopened = try await reopen(queue, live: original, safety: previous, reference: reference)
        #expect(try copies.load(reference) == previous)
        let count = try await reopened.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM food_entries") }
        #expect(count == 5) // The original deleted row also survived the rollback.
    }

    private func installFault(_ fault: Interruption, queue: DatabaseQueue) async throws {
        let sql: String
        switch fault {
        case .insertion:
            sql = """
                CREATE TRIGGER interrupt BEFORE INSERT ON weight_entries BEGIN SELECT RAISE(ABORT, 'stop'); END;
                """
        case .mismatch:
            sql = """
                CREATE TRIGGER mismatch AFTER INSERT ON preferences BEGIN UPDATE preferences SET updated_at=999; END;
                """
        default:
            sql = """
                CREATE TABLE missing(id INTEGER PRIMARY KEY);
                CREATE TABLE deferred(id INTEGER REFERENCES missing(id) DEFERRABLE INITIALLY DEFERRED);
                CREATE TRIGGER fail_commit AFTER UPDATE ON restore_state BEGIN INSERT INTO deferred VALUES (1); END;
                """
        }
        try await queue.write { try $0.execute(sql: sql) }
    }

    @Test func replaceAndRecover() async throws {
        let queue = try await setup()
        let (old, _) = try await keepPrevious(queue)
        let original = try await snapshot(queue)
        var service = RestoreService(queue: queue)
        service.checkpoint = { if $0 == .cleanup { throw Fault() } }
        let preview = try await service.prepare(.file(external))
        try await service.replace(with: preview)
        let first = try #require(try await queue.read(SafetyCopy.reference))
        #expect(first != old)
        #expect(try copies.load(old).createdAt == 234)
        let next = try await reopen(queue, live: preview.target, safety: original, reference: first)
        try await next.write { database in
            try database.execute(sql: """
                UPDATE food_entries SET kcal=300 WHERE kcal=600;
                INSERT INTO daily_details(record_date, note, created_at, updated_at) VALUES ('2026-12-18','新',1,2);
                """)
        }
        let manual = try await BackupFile(BackupCodec.snapshot(next))
        let edited = try LedgerBackup.decode(manual.data)
        #expect(try await next.read(SafetyCopy.reference) == first)
        var undo = RestoreService(queue: next)
        let rollback = try await undo.prepare(.safety)
        #expect(rollback.rollback && rollback.target.sameLedger(as: original))
        undo.checkpoint = { if $0 == .referenced { throw Fault() } }
        await #expect(throws: RestoreFailure.replacement) { try await undo.replace(with: rollback) }
        let restart = try await reopen(next, live: edited, safety: original, reference: first)
        let retry = RestoreService(queue: restart)
        try await retry.replace(with: retry.prepare(.safety))
        let second = try #require(try await restart.read(SafetyCopy.reference))
        #expect(second != first)
        _ = try await reopen(restart, live: original, safety: edited, reference: second)
    }

    @Test(arguments: [false, true])
    func lostCommitAcknowledgement(unreadable: Bool) async throws {
        let queue = try await setup()
        let (prior, _) = try await keepPrevious(queue)
        var service = RestoreService(queue: queue)
        service.checkpoint = { stage in
            if stage == .committed || (stage == .checking && unreadable) { throw Fault() }
        }
        let preview = try await service.prepare(.file(external))
        if unreadable {
            await #expect(throws: RestoreFailure.uncertain) { try await service.replace(with: preview) }
            #expect(try copies.load(prior).createdAt == 234) // No cleanup until the next verified open.
        } else {
            try await service.replace(with: preview)
        }
        let newID = try #require(try await queue.read(SafetyCopy.reference))
        #expect(newID != prior)
        _ = try await reopen(queue, live: preview.target, safety: preview.current, reference: newID)
    }

    enum Damage: CaseIterable { case missing, invalid, changed, switched, badID }

    @Test(arguments: Damage.allCases)
    func unavailableOrChangedCopy(_ damage: Damage) async throws {
        let queue = try await setup()
        let (reference, previous) = try await keepPrevious(queue)
        let service = RestoreService(queue: queue)
        let preview = try await service.prepare(.safety)
        let url = copies.url(for: try #require(UUID(uuidString: reference)))
        let other = UUID()
        try copies.create(previous, id: other)
        switch damage {
        case .missing: try FileManager.default.removeItem(at: url)
        case .invalid: try Data().write(to: url)
        case .changed:
            var changed = previous.tables
            changed[.details]?[0]["note"] = .text("新内容")
            try LedgerBackup(createdAt: previous.createdAt, tables: changed).encoded().write(to: url)
        case .switched: try await queue.write { try SafetyCopy.reference(other, in: $0) }
        case .badID: try await queue.write { try $0.execute(sql: "UPDATE restore_state SET file_id='../bad'") }
        }
        let actual = try await queue.read(SafetyCopy.reference)
        let content = try? Data(contentsOf: url)
        await #expect(throws: RestoreFailure.changed) { try await service.replace(with: preview) }
        try queue.close()
        let reopened = try file.open()
        let next = RestoreService(queue: reopened)
        #expect(try await snapshot(reopened).sameLedger(as: preview.current))
        #expect(try await reopened.read(SafetyCopy.reference) == actual)
        if damage != .switched { #expect((try? Data(contentsOf: url)) == content) }
        if damage == .missing || damage == .invalid || damage == .badID {
            #expect(await next.available() == nil)
            await #expect(throws: RestoreFailure.unavailable) { try await next.prepare(.safety) }
        }
        _ = try await next.prepare(.file(external))
    }
}

extension RestoreTests {
    @Test(arguments: [BackupTable?.none, .templates, .rules, .weights, .details])
    func partialAndEmptyBackups(_ only: BackupTable?) async throws {
        let queue = try await setup()
        let service = RestoreService(queue: queue)
        var tables = try LedgerBackup.decode(BackupFixture.data()).tables
        for table in BackupTable.allCases where table != .preferences && table != only { tables[table] = [] }
        let target = try LedgerBackup(createdAt: 1, tables: tables)
        try target.encoded().write(to: external)
        let preview = try await service.prepare(.file(external))
        #expect(preview.target.summary.isEmpty == (only == nil))
        try await service.replace(with: preview)
        let identifier = try #require(try await queue.read(SafetyCopy.reference))
        _ = try await reopen(queue, live: target, safety: preview.current, reference: identifier)
    }

    @Test func preservedLowercaseIdentifiersRemainEditable() async throws {
        let queue = try await setup()
        let service = RestoreService(queue: queue)
        let data = try #require(String(data: BackupFixture.data(), encoding: .utf8))
        let lowercase = data.replacingOccurrences(of: "A0000000-", with: "a0000000-")
            .replacingOccurrences(of: "B0000000-", with: "b0000000-")
        try Data(lowercase.utf8).write(to: external)
        let preview = try await service.prepare(.file(external))
        try await service.replace(with: preview)
        #expect(try await snapshot(queue).sameLedger(as: preview.target))
        let food = FoodRepository(queue: queue)
        let entries = try await food.entries(on: Day("2026-12-07"))
        let entry = try #require(entries.first)
        _ = try await food.save(FoodDraft(entry: entry), id: entry.id)
        try await food.delete(entry.id)
        let templates = TemplateRepository(queue: queue)
        let template = try #require(try await templates.list().first)
        _ = try await templates.save(template.spec, id: template.id)
        try await templates.delete(template.id)
    }
}

private final class NotionFixtureBundle {}

extension RestoreTests {
    @Test func notionFixtureRestores() async throws {
        let queue = try await setup()
        let original = try await snapshot(queue)
        let url = Bundle(for: NotionFixtureBundle.self).url(forResource: "notion-v1", withExtension: "json")
        let service = RestoreService(queue: queue)
        let preview = try await service.prepare(.file(#require(url)))
        let summary = preview.target.summary
        #expect(summary.range == "2026-12-07"..."2026-12-10")
        #expect(summary.entries == 3 && summary.templates == 0)
        #expect(summary.weights == 1 && summary.details == 3 && summary.rules == 1)
        let rows = try #require(preview.target.tables[.entries])
        #expect(Set(rows.compactMap { $0["id"] }).count == 3)
        #expect(try await snapshot(queue).sameLedger(as: original))
        #expect(await service.available() == nil)

        try await service.replace(with: preview)
        let first = try #require(try await queue.read(SafetyCopy.reference))
        let next = try await reopen(queue, live: preview.target, safety: original, reference: first)
        let exported = try await BackupFile(BackupCodec.snapshot(next))
        #expect(try LedgerBackup.decode(exported.data).sameLedger(as: preview.target))
        let undo = RestoreService(queue: next)
        var wrongType = try #require(JSONSerialization.jsonObject(with: exported.data) as? [String: Any])
        wrongType["type"] = "calorie-note.notion-snapshot"
        try JSONSerialization.data(withJSONObject: wrongType).write(to: external)
        await #expect(throws: RestoreFailure.invalid) { try await undo.prepare(.file(external)) }
        #expect(try await snapshot(next).sameLedger(as: preview.target))
        #expect(try await next.read(SafetyCopy.reference) == first)

        try await verifyNotionDays(next)
        try await verifyIndependentEdits(next)
        let edited = try await snapshot(next)
        try await undo.replace(with: undo.prepare(.safety))
        let second = try #require(try await next.read(SafetyCopy.reference))
        _ = try await reopen(next, live: original, safety: edited, reference: second)
    }

    private func verifyNotionDays(_ queue: DatabaseQueue) async throws {
        let history = try await ReuseQuery(queue: queue).search("牛奶")
        #expect(history.templates.isEmpty && history.history.count == 1)
        #expect(history.history.first?.name == "牛奶500ml")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let today = try Day("2026-12-18")
        #expect(try await days.load(Day("2026-12-06"), today: today).summary.target == nil)
        let first = try await days.load(Day("2026-12-07"), today: today)
        #expect(first.weights.map(\.grams) == [61230])
        #expect(first.entries.isEmpty && first.summary.known == nil && first.summary.balance == nil)
        #expect(first.summary.target == 2200 && first.summary.level == nil)
        let note = try await days.load(Day("2026-12-08"), today: today)
        #expect(note.detail.note == "原备注\n酒精咖啡茶：原文" && note.summary.included)
        let current = try await days.load(today, today: today)
        #expect(current.summary.target == 2200 && current.summary.delta == 600)
    }

    private func verifyIndependentEdits(_ queue: DatabaseQueue) async throws {
        let food = FoodRepository(queue: queue)
        let days = DayRepository(queue: queue, food: food)
        let date = try Day("2026-12-09")
        let entry = try #require(try await food.entries(on: date).first)
        var draft = FoodDraft(entry: entry)
        let extra = try await food.save(draft, id: nil)
        #expect(try await days.load(date, today: date).summary.known == 300)
        try await food.delete(extra.id)
        #expect(try await food.entries(on: date) == [entry])
        let levels: [(String, Level?)] = [("2200", .green), ("2201", .yellow), ("2799", .yellow), ("2800", .red),
                                         ("0", .green), ("", .green)]
        for (text, level) in levels {
            draft.kcalText = text
            _ = try await food.save(draft, id: entry.id)
            let summary = try await days.load(date, today: date).summary
            #expect(summary.level == level && !summary.included)
            let past = try await days.load(date, today: date.adding(days: 1)).summary
            #expect(past.known == Decimal(Int64(text) ?? 0) && past.level == level)
            #expect(past.included == (text != "0" && !text.isEmpty))
        }
        for offset in [-1, 1] {
            let other = try await days.load(date.adding(days: offset), today: date)
            #expect(other.entries.count == 1 && other.summary.known == 150)
            #expect(other.summary.included == (offset < 0))
        }
    }
}
