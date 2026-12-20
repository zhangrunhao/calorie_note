import Foundation
import Observation

@MainActor @Observable
final class ReviewModel {
    typealias Make = @MainActor (ClosedRange<Day>, Day) async throws -> ReviewFile
    enum Outcome { case saved, cancelled, failed }

    let statistics: StatisticsModel
    private let make: Make
    var start: Day
    var end: Day
    private(set) var loadFailed = false
    private(set) var exporting = false
    private var result: (input: Input, message: String)?
    private var loading: Input?
    private var previewed: Input?
    private var cached: (input: Input, file: ReviewFile)?
    @ObservationIgnored private var request = 0

    struct Input: Equatable {
        let start: Day
        let end: Day
        let today: Day
        let revision: Int
        let writing: Bool
    }

    var input: Input {
        Input(start: start, end: end, today: statistics.session.today,
              revision: statistics.session.revision,
              writing: !statistics.saving.isEmpty || !statistics.session.writes.canExport)
    }

    // If today changes while the system dialog is open, refresh after it closes.
    var refreshKey: Input? { exporting ? nil : input }
    var message: String? { result?.input == input ? result?.message : nil }
    var invalidRange: Bool { start > end }
    var busy: Bool { loading == input || input.writing || exporting }
    var file: ReviewFile? { cached?.input == input ? cached?.file : nil }
    var needsReview: Bool { previewed != nil && previewed != input }

    init(statistics: StatisticsModel, range: ClosedRange<Day>? = nil, make: @escaping Make) {
        self.statistics = statistics
        self.make = make
        let today = statistics.session.today
        let initial = range ?? (try? Periods.previousWeek(today: today)) ?? today...today
        start = initial.lowerBound
        end = initial.upperBound
    }

    func previousWeek() {
        guard let week = try? Periods.previousWeek(today: statistics.session.today) else { return }
        start = week.lowerBound
        end = week.upperBound
    }

    func prepare() async {
        guard !busy, file == nil else { return }
        request += 1
        let current = request
        let key = input
        loadFailed = false
        result = nil
        cached = nil
        loading = key
        defer { if request == current { loading = nil } }
        guard !invalidRange else { return }
        do {
            let result = try await make(key.start...key.end, key.today)
            guard current == request, key == input, !Task.isCancelled else { return }
            cached = (key, result)
        } catch {
            guard current == request, key == input, !Task.isCancelled else { return }
            loadFailed = true
        }
    }

    func confirmPreview() -> Bool {
        guard !busy, file != nil else { return false }
        result = nil
        previewed = input
        return true
    }

    func beginExport() -> ReviewFile? {
        guard !busy, !needsReview, let file else { return nil }
        exporting = true
        result = nil
        return file
    }

    func finish(_ outcome: Outcome) {
        exporting = false
        guard let key = cached?.input else { return }
        switch outcome {
        case .saved: result = (key, "复盘文件已保存。")
        case .cancelled: result = nil
        case .failed: result = (key, "保存失败，请检查可用空间和保存位置后重试。")
        }
    }
}
