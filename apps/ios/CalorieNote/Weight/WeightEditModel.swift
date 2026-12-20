import Observation

@MainActor @Observable
final class WeightEditModel: Identifiable {
    private let load: @MainActor (Day) async throws -> DaySnapshot
    @ObservationIgnored private var request = 0
    private(set) var day: Day
    private(set) var expected: WeightEntry?
    private(set) var loading = false
    private(set) var loadFailed = false
    private var input: String?

    // Only a user's draft can follow a change of date. Never copy another day's reading.
    var kilograms: String {
        get { input ?? expected?.kilograms ?? "" }
        set {
            guard !loading, !loadFailed else { return }
            input = newValue == expected?.kilograms ? nil : newValue
        }
    }

    var canSave: Bool { !loading && !loadFailed && !kilograms.isEmpty }

    init(snapshot: DaySnapshot, load: @escaping @MainActor (Day) async throws -> DaySnapshot) {
        self.load = load
        day = snapshot.summary.day
        expected = snapshot.primaryWeight
    }

    func select(_ day: Day) async {
        request += 1
        let token = request
        self.day = day
        expected = nil
        loading = true
        loadFailed = false
        defer { if token == request { loading = false } }
        do {
            let snapshot = try await load(day)
            guard token == request else { return }
            expected = snapshot.primaryWeight
            if expected != nil { input = nil }
        } catch {
            if token == request { loadFailed = true }
        }
    }
}
