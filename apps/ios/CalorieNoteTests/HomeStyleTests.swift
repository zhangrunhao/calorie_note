import Foundation
import GRDB
import Testing

struct HomeStyleTests {
    @Test func resolveSavedStyle() {
        #expect(HomeStyle.fallback == .ring)
        #expect(HomeStyle.resolve(nil) == .ring && HomeStyle.resolve("bad") == .ring)
        #expect(HomeStyle.allCases.map(\.title) == ["餐盘圆环", "半弧刻度"])
        for style in HomeStyle.allCases {
            #expect(HomeStyle.resolve(style.rawValue) == style)
        }
    }

    @Test func separateInstallationAndTestRuns() {
        let run = UUID()
        #expect(HomePreference.style.storageKey(testID: nil) == "home.summaryStyle")
        #expect(HomePreference.sleep.storageKey(testID: nil) == "home.showSleep")
        #expect(HomePreference.autoUpload.storageKey(testID: nil) == "backup.autoUpload")
        for preference in [HomePreference.style, .sleep, .autoUpload] {
            let key = preference.storageKey(testID: nil)
            #expect(preference.storageKey(testID: run) == "\(key).\(run.uuidString)")
            #expect(preference.storageKey(testID: run) != preference.storageKey(testID: UUID()))
        }
    }
}

extension RestoreTests {
    @Test func styleOutsideLedger() async throws {
        let queue = try await setup()
        let today = try Day("2026-12-18")
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let weights = WeightRepository(queue: queue)
        _ = try await weights.save(day: today, grams: 63_250, expected: nil)
        try await days.apply(.sleep(5), on: today)
        let incoming = try await snapshot(queue)
        try incoming.encoded().write(to: external)
        try await days.apply(.sleep(2), on: today)
        _ = try await weights.save(day: Day("2026-12-08"), grams: 65_970, expected: nil)
        try await days.apply(.note("早期记录"), on: Day("2025-12-15"))
        let before = try await snapshot(queue)

        let encodedBefore = try before.encoded()
        let run = UUID()
        let defaults = UserDefaults.standard
        let style = HomePreference.style.storageKey(testID: run)
        let sleep = HomePreference.sleep.storageKey(testID: run)
        let autoUpload = HomePreference.autoUpload.storageKey(testID: run)
        defer {
            defaults.removeObject(forKey: style)
            defaults.removeObject(forKey: sleep)
            defaults.removeObject(forKey: autoUpload)
        }
        defaults.set(HomeStyle.arc.rawValue, forKey: style)
        defaults.set(false, forKey: sleep)
        defaults.set(true, forKey: autoUpload)
        let after = try await snapshot(queue)
        #expect(after.sameLedger(as: before))
        #expect(try after.encoded() == encodedBefore)

        let service = RestoreService(queue: queue)
        try await service.replace(with: service.prepare(.file(external)))
        let reference = try #require(try await queue.read(SafetyCopy.reference))
        let next = try await reopen(queue, live: incoming, safety: before, reference: reference)
        #expect(defaults.string(forKey: style) == "arc" && defaults.object(forKey: sleep) as? Bool == false)
        #expect(defaults.bool(forKey: autoUpload))
        defaults.set(true, forKey: sleep)
        defaults.set(false, forKey: autoUpload)
        try await verifyMetrics(next, today: today, sleep: 5, previousGrams: 61_230, firstWeek: "2026-12-07")
        let undo = RestoreService(queue: next)
        try await undo.replace(with: undo.prepare(.safety))
        let second = try #require(try await next.read(SafetyCopy.reference))
        let final = try await reopen(next, live: before, safety: incoming, reference: second)
        #expect(defaults.string(forKey: style) == "arc" && defaults.bool(forKey: sleep))
        #expect(defaults.object(forKey: autoUpload) as? Bool == false)
        try await verifyMetrics(final, today: today, sleep: 2, previousGrams: 63_600, firstWeek: "2025-12-15")
    }

    private func verifyMetrics(_ queue: DatabaseQueue, today: Day, sleep: Int,
                               previousGrams: Int, firstWeek: String) async throws {
        let days = DayRepository(queue: queue, food: FoodRepository(queue: queue))
        let home = try await days.load(today, today: today)
        let history = try await days.weekly(scope: .year, anchor: nil, today: today)
        #expect(home.detail.sleep == sleep)
        #expect(home.previousWeight == Decimal(previousGrams) / 1000)
        #expect(home.previousWeight == history.rows.dropLast().last?.weight)
        #expect(home.primaryWeight?.grams == 63_250 && home.weightComparison != nil)
        #expect(history.periods.first.iso == firstWeek)
    }
}
