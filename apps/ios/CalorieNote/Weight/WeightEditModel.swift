import Foundation
import Observation

@MainActor @Observable
final class WeightEditModel: Identifiable {
    private let load: @MainActor (Day) async throws -> DaySnapshot
    @ObservationIgnored private var request = 0
    let day: Day
    private(set) var expected: WeightEntry?
    private(set) var previousWeight: Decimal?
    private(set) var loading = false
    private(set) var loadFailed = false
    private var input: String?

    var kilograms: String {
        get { input ?? expected?.kilograms ?? "" }
        set {
            guard !loading, !loadFailed else { return }
            input = newValue == expected?.kilograms ? nil : newValue
        }
    }

    var comparison: WeightComparison? {
        WeightComparison(grams: try? WeightEntry.parseGrams(kilograms), previousWeight: previousWeight)
    }

    var canSave: Bool { !loading && !loadFailed && !kilograms.isEmpty }

    init(snapshot: DaySnapshot, load: @escaping @MainActor (Day) async throws -> DaySnapshot) {
        self.load = load
        day = snapshot.summary.day
        expected = snapshot.primaryWeight
        previousWeight = snapshot.previousWeight
    }

    func reload() async {
        request += 1
        let token = request
        loading = true
        loadFailed = false
        defer { if token == request { loading = false } }
        do {
            let snapshot = try await load(day)
            guard token == request else { return }
            guard snapshot.summary.day == day else {
                loadFailed = true
                return
            }
            expected = snapshot.primaryWeight
            previousWeight = snapshot.previousWeight
            input = nil
        } catch {
            if token == request { loadFailed = true }
        }
    }
}
