import Foundation
import GRDB
import Testing

/// The same ledger goes through the file importer, everyday edits, export and rollback.
struct DailyReviewTests {
    @Test func oldFileToDailyLog() async throws {
        let file = TestDatabase()
        let queue = try file.open()
        let url = file.url.deletingLastPathComponent().appending(path: "legacy.json")
        let original = try BackupFixture.data()
        try original.write(to: url)
        let service = RestoreService(queue: queue)
        let preview = try await service.prepare(.file(url))
        #expect(preview.target.summary.weights == 1)
        #expect(try await BackupCodec.snapshot(queue).summary.isEmpty)
        try await service.replace(with: preview)
        #expect(try Data(contentsOf: url) == original)

        let today = try Day("2026-12-09")
        let monday = try Day("2026-12-07")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let oldDay = try await days.load(monday, today: today)
        #expect(oldDay.weights.map(\.grams) == [61_230])
        #expect(oldDay.summary.known == 1_200 && oldDay.summary.unknown == 1)
        #expect(oldDay.summary.target == 1_000 && oldDay.summary.level == .red)
        let imported = try await days.summaries(in: monday...today, today: today)
        #expect(imported.map(\.summary.mode) == [.auto, .auto, .auto])
        #expect(imported.map(\.summary.included) == [true, false, false])

        let templates = TemplateRepository(queue: queue)
        let existing = try await templates.list().map(\.id)
        let spec = try FoodSpec(name: "番茄炒鸡蛋", kcal: 300, category: .meal)
        let added = try await templates.save(spec, id: nil)
        #expect(try await templates.list().map(\.id) == [added.id] + existing)
        let result = try await ReuseQuery(queue: queue).search("鸡蛋番茄")
        #expect(result.templates.map(\.id) == [added.id])
        let meal = try await days.food.save(spec.draft(on: today), id: nil)
        var draft = FoodDraft(entry: meal)
        draft.day = try today.adding(days: 2)
        let moved = try await days.food.save(draft, id: meal.id)
        let future = try await days.load(moved.values.day, today: today)
        #expect(future.summary.known == 300 && !future.summary.included)
        #expect(moved.id == meal.id && moved.createdAt == meal.createdAt)

        let order = Array(existing.reversed()) + [added.id]
        try await templates.reorder(order, expected: [added.id] + existing)
        try await days.apply(.mode(.exclude), on: monday)
        try await days.apply(.note("更新的备注"), on: monday)
        try await days.changeGoal(.save(2200), today: today)
        try await verifyRoundTrip(file, queue: queue, monday: monday, order: order)
        #expect(try Data(contentsOf: url) == original)
    }

    private func verifyRoundTrip(_ file: TestDatabase, queue: DatabaseQueue, monday: Day, order: [UUID]) async throws {
        let exported = try await BackupFile(BackupCodec.snapshot(queue))
        let url = file.url.deletingLastPathComponent().appending(path: exported.filename)
        try exported.data.write(to: url)
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        try await days.apply(.mode(.auto), on: monday)
        let before = try await BackupCodec.snapshot(queue)
        let service = RestoreService(queue: queue)
        try await service.replace(with: service.prepare(.file(url)))
        try queue.close()

        let reopened = try file.open()
        let today = try monday.adding(days: 5)
        let restored = DayRepository(queue: reopened, food: FoodRepository(queue: reopened))
        let snapshot = try await restored.load(monday, today: today)
        #expect(snapshot.summary.target == 1000 && snapshot.todayTarget == 2200)
        #expect(snapshot.summary.delta == 200 && snapshot.summary.balance == -200 && snapshot.summary.level == .red)
        #expect(snapshot.detail == DayDetail(note: "更新的备注", sleep: 4, workout: "散步", target: 1000, mode: .exclude))
        #expect(try await TemplateRepository(queue: reopened).list().map(\.id) == order)
        let after = try await restored.weekly(scope: .year, anchor: nil, today: today).rows
        #expect(after.count == 1 && after.first?.calories == 300 && after.first?.calorieDays == 1)
        #expect(after.first?.weight == Decimal(61_230) / 1000 && after.first?.weightDays == 1)
        let undo = RestoreService(queue: reopened)
        try await undo.replace(with: undo.prepare(.safety))
        #expect(try await BackupCodec.snapshot(reopened).sameLedger(as: before))
        let rolledBack = try await restored.load(monday, today: today).summary
        #expect(rolledBack.balance == -200 && rolledBack.level == .red && rolledBack.included)
        let reverted = try await restored.weekly(scope: .year, anchor: nil, today: today).rows
        #expect(reverted.first?.calories == 750 && reverted.first?.calorieDays == 2)
        #expect(reverted.first?.weight == after.first?.weight)
    }
}
