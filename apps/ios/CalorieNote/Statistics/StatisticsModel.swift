import Observation

@MainActor @Observable
final class StatisticsModel {
    struct Query: Equatable {
        let scope: WeeklyScope
        let anchor: Day?
        let page: Int
        let navigation: Int
        let today: Day
        let revision: Int
    }

    typealias Read = @MainActor (Query) async throws -> WeeklyResult

    let session: LedgerSession
    private let read: Read
    private(set) var scope: WeeklyScope = .recent
    private var anchor: Day?
    private var page = 0
    private var selectedMonday: Day?
    private var navigation = 0
    private var loaded: WeeklyResult?
    private var loadedQuery: Query?
    private var failedQuery: Query?
    @ObservationIgnored private var request = 0

    init(session: LedgerSession, read: @escaping Read) {
        self.session = session
        self.read = read
    }

    convenience init(session: LedgerSession, repository: DayRepository) {
        self.init(session: session) { query in
            try await repository.weekly(scope: query.scope, anchor: query.anchor, page: query.page, today: query.today)
        }
    }

    var query: Query {
        Query(scope: scope, anchor: anchor, page: page, navigation: navigation,
              today: session.today, revision: session.revision)
    }

    var result: WeeklyResult? { loadedQuery == query ? loaded : nil }
    var readFailed: Bool { failedQuery == query }

    var visible: [WeeklyRow] { result?.rows ?? [] }

    // Selection belongs to the chart, not the read key. Always display this revision's values.
    var selectedWeek: WeeklyRow? {
        guard let rows = result?.rows else { return nil }
        return rows.first { $0.id == selectedMonday } ?? rows.last
    }

    func selectWeek(_ monday: Day) {
        guard scope == .year, monday != selectedMonday, visible.contains(where: { $0.id == monday }) else { return }
        selectedMonday = monday
    }

    func show(_ next: WeeklyScope) {
        guard scope != next || anchor != nil || page != 0 else { return }
        scope = next
        selectedMonday = nil
        anchor = nil
        page = 0
        navigation += 1
    }

    func canMove(_ steps: Int) -> Bool {
        guard steps != 0, let result else { return false }
        return steps < 0 ? result.range.lowerBound > result.periods.first : !result.range.contains(session.today)
    }

    func move(_ steps: Int) {
        guard canMove(steps), let result else { return }
        switch scope {
        case .year:
            page -= steps.signum()
        case .recent:
            guard let start = try? result.range.lowerBound.adding(days: steps * 7),
                  let next = try? result.periods.range(scope: .recent, anchor: start) else { return }
            anchor = next.contains(session.today) ? nil : next.lowerBound
        }
        // SwiftUI can coalesce A → B → A before starting the next task.
        navigation += 1
    }

    func reload() async {
        guard !Task.isCancelled else { return }
        request += 1
        let number = request
        let key = query
        failedQuery = nil
        do {
            let response = try await read(key)
            guard number == request, key == query, !Task.isCancelled else { return }
            // A shorter ledger or an earlier local week may have clamped this request.
            switch scope {
            case .year:
                page = response.periods.yearPage(key.page).index
            case .recent:
                anchor = response.range.contains(key.today) ? nil : response.range.lowerBound
            }
            if let selectedMonday, !response.range.contains(selectedMonday) { self.selectedMonday = nil }
            loaded = response
            loadedQuery = query
        } catch {
            guard number == request, key == query, !Task.isCancelled else { return }
            loaded = nil
            failedQuery = key
        }
    }
}
