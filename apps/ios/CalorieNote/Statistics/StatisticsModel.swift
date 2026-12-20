import Foundation
import Observation

@MainActor @Observable
final class StatisticsModel {
    typealias Read = @MainActor (ClosedRange<Day>, Day) async throws -> [DaySummary]
    typealias Write = @MainActor (StatsMode, Day, Day) async throws -> Void

    let session: LedgerSession
    private let read: Read
    private let write: Write
    private(set) var period: Period = .week
    var showsChart = true
    private(set) var rows: [PeriodRow] = []
    private(set) var readFailed = false
    private(set) var saving = Set<Day>()
    var writeError: String?
    private var anchor: Day?
    private var page = 0
    private var selectedID: Day?
    @ObservationIgnored private var request = 0

    struct Query: Equatable {
        let period: Period
        let range: ClosedRange<Day>
        let today: Day
        let revision: Int
    }

    var range: ClosedRange<Day> {
        let day = anchor ?? session.today
        return (try? Periods.range(period, anchor: day, page: page)) ?? day...day
    }

    var query: Query {
        Query(period: period, range: range, today: session.today, revision: session.revision)
    }

    var selected: PeriodRow? { rows.first { $0.id == selectedID } }
    var isRecent: Bool { range == (try? Periods.range(period, anchor: session.today)) }

    init(session: LedgerSession, read: @escaping Read, write: @escaping Write) {
        self.session = session
        self.read = read
        self.write = write
    }

    convenience init(session: LedgerSession, repository: DayRepository) {
        self.init(session: session, read: { range, today in
            try await repository.summaries(in: range, today: today).map(\.summary)
        }, write: { mode, day, today in
            try await repository.apply([.mode(mode)], on: day, today: today)
        })
    }

    func changePeriod(_ next: Period) {
        guard next != period else { return }
        period = next
        recent()
    }

    func canMove(_ offset: Int) -> Bool {
        (try? Periods.range(period, anchor: anchor ?? session.today, page: page + offset)) != nil
    }

    func move(_ offset: Int) {
        guard canMove(offset) else { return }
        anchor = anchor ?? session.today
        page += offset
        clearPage()
    }

    func recent() {
        anchor = nil
        page = 0
        clearPage()
    }

    private func clearPage() {
        request += 1
        selectedID = nil
        rows = []
        readFailed = false
    }

    func select(_ day: Day) {
        anchor = anchor ?? session.today
        selectedID = day
    }

    func setMode(_ mode: StatsMode, on day: Day) async {
        guard saving.insert(day).inserted else { return }
        defer { saving.remove(day) }
        writeError = nil
        do {
            try await write(mode, day, session.today)
            session.didWrite(on: nil)
        } catch {
            writeError = "\(day.iso) 的统计设置未保存，请重试。"
        }
    }

    func reload() async {
        request += 1
        let number = request
        let key = query
        readFailed = false
        do {
            let days = try await read(key.range, key.today)
            guard number == request, key == query, !Task.isCancelled else { return }
            rows = try CalorieSeries.rows(days, by: key.period)
            // Keep the user's selection even when the last counted day is excluded.
            guard selected == nil else { return }
            let previous = try? Periods.previousWeek(today: key.today)
            let preferred = rows.first { period == .week && $0.range == previous && $0.value != nil }
            selectedID = (preferred ?? rows.last { $0.value != nil })?.id
        } catch {
            guard number == request, key == query, !Task.isCancelled else { return }
            readFailed = true
        }
    }
}
