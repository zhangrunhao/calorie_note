import Foundation
import Testing

struct CalorieEngineTests {
    private func summary(_ kcal: [Int64?], target: Int64? = nil, delta: Int64? = nil,
                         mode: StatsMode = .auto, offset: Int = -1) throws -> DaySummary {
        let today = try Day("2026-12-31")
        let facts = DayFacts(day: try today.adding(days: offset), kcals: kcal, target: target, delta: delta, mode: mode)
        return CalorieEngine.evaluate(facts, today: today)
    }

    @Test func knownVersusZero() throws {
        let inputs: [[Int64?]] = [[], [nil], [nil, 0], [nil, 0, 150], [50, 0, 150]]
        let days = try inputs.map { try summary($0) }
        #expect(days.map(\.known) == [nil, 0, 0, 150, 200])
        #expect(days.map(\.unknown) == [0, 1, 1, 1, 0])
        #expect(days.allSatisfy { $0.balance == nil && $0.level == nil })
        let below = try summary([.max, 399], target: .max, delta: 400)
        #expect(below.balance == -399 && below.level == .yellow)
        let large = try summary([.max, .max], target: .max, delta: .max)
        #expect(large.known == Decimal(Int64.max) * 2 && large.level == .red)
    }

    @Test func bandsAndBalance() throws {
        let noDelta = try [[1000], [1900], [1900, nil]].map { try summary($0, target: 1800) }
        #expect(noDelta.map(\.balance) == [800, -100, -100])
        #expect(noDelta.allSatisfy { $0.level == nil && $0.included })
        let bands = try [0, 1560, 2200, 2201, 2799, 2800].map { try summary([$0], target: 2200, delta: 600) }
        #expect(bands.map(\.level) == [.green, .green, .green, .yellow, .yellow, .red])
        #expect(bands.map(\.balance) == [2200, 640, 0, -1, -599, -600])
        #expect([Level.green, .yellow, .red].map(\.title) == ["减脂范围", "平稳体重", "热量超标"])
        let mixed = try [[800, nil], [2201, nil]].map { try summary($0, target: 2200, delta: 600) }
        #expect(mixed.map(\.balance) == [1400, -1] && mixed.map(\.level) == [.green, .yellow])
        #expect(mixed.allSatisfy { $0.included })
        let zeros = try [[nil], [nil, 0]].map { try summary($0, target: 2200, delta: 600) }
        #expect(zeros.allSatisfy { $0.known == 0 && $0.balance == 2200 && $0.level == .green && !$0.included })
        let empty = try summary([], target: 2200, delta: 600)
        #expect(empty.level == nil && empty.balance == nil && empty.known == nil)
    }

    @Test func gradeNotice() throws {
        let today = try Day("2026-12-31")
        func rise(_ from: [Int64?], _ total: Int64, target: Int64? = 2200, delta: Int64? = 600,
                  offset: Int = 0) throws -> Level? {
            let before = try summary(from, target: target, delta: delta, offset: offset)
            let after = try summary([total], target: target, delta: delta, offset: offset)
            return CalorieEngine.rise(before: before, after: after, today: today)
        }
        let rises = try [rise([2200], 2201), rise([2201], 2800), rise([2200], 2800), rise([2201], 2202),
                         rise([2200], 2201, target: nil), rise([2200], 2201, delta: nil),
                         rise([2200], 2201, offset: -1), rise([2200], 2201, offset: 1)]
        #expect(rises == [.yellow, .red, .red, nil, nil, nil, nil, nil])
        #expect(try rise([], 2800) == nil)
        #expect(try rise([nil], 2800) == .red)
        #expect(try rise([2800], 2201) == nil)
    }

    @Test func effectiveDays() throws {
        let pair = try [summary([2000], offset: -3), summary([2200], offset: -2)]
        let auto = try CalorieEngine.average(pair + [summary([0])])
        let excluded = try summary([2400], mode: .exclude, offset: -4)
        let manual = CalorieEngine.average(pair + [excluded])
        #expect(auto.value == 2100 && auto.count == 2)
        #expect(excluded.known == 2400 && !excluded.included)
        #expect(manual.value == auto.value && manual.count == auto.count)
        let fractional = try CalorieEngine.average([summary([1000]), summary([1001], offset: -2)])
        #expect(fractional.value == 1000.5)
        let current = try summary([300], offset: 0)
        #expect(CalorieEngine.average([current]).value == nil)
        let tomorrow = try summary([300], offset: 1)
        #expect(!current.included && !tomorrow.included)
        #expect(tomorrow.known == 300)
        let empty = try CalorieEngine.average([summary([]), summary([nil]), summary([0]), current, tomorrow])
        #expect(empty.value == nil && empty.count == 0)
        let next = try current.day.adding(days: 1)
        for mode in [StatsMode.auto, .exclude] {
            let facts = DayFacts(day: current.day, kcals: [300], target: nil, delta: nil, mode: mode)
            let rechecked = CalorieEngine.evaluate(facts, today: next)
            #expect(rechecked.included == (mode == .auto))
            #expect(rechecked.known == 300)
        }
    }
}
