import Foundation
import Observation

@MainActor @Observable
final class LedgerSession {
    let writes: LedgerWrites
    private(set) var restored: Bool
    private(set) var today: Day
    private var pinnedDay: Day?
    private(set) var entryDay: Day?
    private(set) var snapshot: DaySnapshot?
    private(set) var readError: String?
    private(set) var revision = 0

    var homeDay: Day { entryDay ?? pinnedDay ?? today }
    var selectedDay: Day { entryDay ?? homeDay }

    private let load: @MainActor (Day, Day) async throws -> DaySnapshot
    @ObservationIgnored private var request = 0

    init(today: Day, restored: Bool = false, writes: LedgerWrites = LedgerWrites(),
         load: @escaping @MainActor (Day, Day) async throws -> DaySnapshot) {
        self.writes = writes
        self.restored = restored
        self.today = today
        self.load = load
    }

    func dismissRestoreNotice() { restored = false }

    func select(_ day: Day) {
        guard entryDay == nil else { return }
        pinnedDay = day == today ? nil : day
        invalidate()
    }

    func beginEntry() {
        guard entryDay == nil else { return }
        entryDay = homeDay
    }

    func finishEntry() {
        guard let day = entryDay else { return }
        pinnedDay = day == today ? nil : day
        entryDay = nil
    }

    func refreshToday(_ instant: Date, zone: TimeZone) {
        let newDay = Day.local(instant, zone: zone)
        guard newDay != today else { return }
        today = newDay
        invalidate()
    }

    func didWrite(on day: Day?) {
        if let day, entryDay == nil { select(day) } else { invalidate() }
    }

    private func invalidate() {
        revision += 1
        request += 1
        snapshot = nil
        readError = nil
    }

    func reload() async {
        // A → B → A must not accept the first A, even if cancellation is ignored.
        request += 1
        let current = request
        readError = nil
        do {
            let result = try await load(selectedDay, today)
            guard current == request, !Task.isCancelled else { return }
            snapshot = result
        } catch {
            guard current == request, !Task.isCancelled else { return }
            readError = restored ? "数据已恢复，首页读取失败，请重新加载。" : "读取失败，请重新加载。"
        }
    }
}
