import Foundation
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
        let key = HomeStyle.storageKey(testID: nil)
        #expect(key == "home.summaryStyle")
        #expect(HomeStyle.storageKey(testID: run) == "\(key).\(run.uuidString)")
        #expect(HomeStyle.storageKey(testID: run) != HomeStyle.storageKey(testID: UUID()))
    }
}

extension RestoreTests {
    @Test func styleOutsideLedger() async throws {
        let queue = try await setup()
        let before = try await snapshot(queue)
        let defaults = UserDefaults.standard
        let key = HomeStyle.storageKey(testID: UUID())
        defer { defaults.removeObject(forKey: key) }
        let saved = HomeStyle.arc.rawValue
        defaults.set(saved, forKey: key)
        let afterStyleChange = try await snapshot(queue)
        #expect(before.sameLedger(as: afterStyleChange))

        let service = RestoreService(queue: queue)
        try await service.replace(with: service.prepare(.file(external)))
        let restored = try await snapshot(queue)
        #expect(!restored.sameLedger(as: before))
        #expect(defaults.string(forKey: key) == saved)
        try await service.replace(with: service.prepare(.safety))
        #expect(try await snapshot(queue).sameLedger(as: before))
        #expect(defaults.string(forKey: key) == saved)
    }
}
