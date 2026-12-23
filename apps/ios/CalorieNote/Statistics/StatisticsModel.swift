import Observation

@MainActor @Observable
final class StatisticsModel {
    struct Query: Equatable {
        let scope: WeeklyScope
        let anchor: Day?
        let today: Day
        let revision: Int
    }

    typealias Read = @MainActor (Query) async throws -> WeeklyResult

    let session: LedgerSession
    private let read: Read
    private(set) var scope: WeeklyScope = .recent
    private var anchor: Day?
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
            try await repository.weekly(scope: query.scope, anchor: query.anchor, today: query.today)
        }
    }

    var query: Query {
        Query(scope: scope, anchor: scope == .recent ? anchor : nil, today: session.today, revision: session.revision)
    }

    var result: WeeklyResult? { loadedQuery == query ? loaded : nil }
    var readFailed: Bool { failedQuery == query }

    // All-history keeps one scale for the entire series, moving a readable viewport over it.
    var lastPosition: Int { max(0, (result?.rows.count ?? 0) - 10) }

    var position: Int {
        guard scope == .all, let anchor, let rows = result?.rows else { return lastPosition }
        var low = 0
        var high = lastPosition
        while low < high {
            let mid = (low + high) / 2
            if rows[mid].id < anchor { low = mid + 1 } else { high = mid }
        }
        return low
    }

    var visible: [WeeklyRow] {
        guard let rows = result?.rows else { return [] }
        return Array(rows.dropFirst(position).prefix(10))
    }

    func show(_ next: WeeklyScope) {
        guard scope != next || anchor != nil else { return }
        scope = next
        setAnchor(nil)
    }

    func seek(_ index: Int) {
        guard scope == .all, let result, (0...lastPosition).contains(index) else { return }
        setAnchor(index == lastPosition ? nil : result.rows[index].id)
    }

    func canMove(_ weeks: Int) -> Bool {
        guard let result else { return false }
        if scope == .all { return weeks < 0 ? position > 0 : position < lastPosition }
        return weeks < 0 ? result.range.lowerBound > result.periods.first : !result.range.contains(session.today)
    }

    func move(_ weeks: Int) {
        guard canMove(weeks), let result else { return }
        if scope == .all {
            seek(min(lastPosition, max(0, position + weeks)))
        } else if let start = try? result.range.lowerBound.adding(days: weeks * 7),
                  let next = try? result.periods.range(scope: .recent, anchor: start) {
            setAnchor(next.contains(session.today) ? nil : next.lowerBound)
        }
    }

    private func setAnchor(_ day: Day?) {
        anchor = day
        if scope == .recent || loadedQuery?.scope != scope {
            request += 1
            loaded = nil
            loadedQuery = nil
            failedQuery = nil
        }
    }

    func reload() async {
        request += 1
        let number = request
        let key = query
        failedQuery = nil
        do {
            let response = try await read(key)
            guard number == request, key == query, !Task.isCancelled else { return }
            loaded = response
            loadedQuery = key
        } catch {
            guard number == request, key == query, !Task.isCancelled else { return }
            loaded = nil
            failedQuery = key
        }
    }
}
