import Foundation
import GRDB
import SwiftUI

@MainActor @Observable
final class LedgerStore {
    let days: DayRepository
    let weights: WeightRepository
    let session: LedgerSession
    let submission: FoodSubmission

    init(queue: DatabaseQueue, today: Day) {
        let food = FoodRepository(queue: queue)
        days = DayRepository(queue: queue, food: food)
        weights = WeightRepository(queue: queue)
        session = LedgerSession(today: today, load: days.load)
        submission = FoodSubmission { try await $0.perform(using: food) }
    }

    func makeEntry() -> FoodEntryModel {
        let food = days.food
        return FoodEntryModel(session: session, templates: TemplateRepository(queue: days.queue),
                              search: ReuseQuery(queue: days.queue).search,
                              save: { try await food.save($0, id: nil) }, rise: days.rise)
    }
}

@main
struct CalorieNoteApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: LedgerStore?
    @State private var openError: String?
    @State private var attempt = 0

    private var clock: (instant: Date, zone: TimeZone) {
        #if CALORIE_TESTING
        (Date(timeIntervalSince1970: 1_797_595_200), .gmt)
        #else
        (.now, .current)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    NavigationStack { LedgerView() }
                        .environment(store)
                        .environment(store.session)
                        .environment(store.submission)
                        .task(id: store.session.revision) { await store.session.reload() }
                } else if let openError {
                    ContentUnavailableView {
                        Label("无法打开本地记录", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(openError)
                    } actions: {
                        Button("重试") { attempt += 1 }
                    }
                } else {
                    ProgressView("正在打开记录")
                }
            }
            .preferredColorScheme(.light)
            .tint(LedgerInk.blue)
            .task(id: attempt) { await openDatabase() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshDay() }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.significantTimeChangeNotification
            )) { _ in refreshDay() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refreshDay() }
        }
    }

    private func refreshDay() {
        let current = clock
        store?.session.refreshToday(current.instant, zone: current.zone)
    }

    private func openDatabase() async {
        guard store == nil else { return }
        openError = nil
        do {
            let queue = try await Task.detached(priority: .userInitiated) {
                let url = try StoreLocation.url(
                    root: .applicationSupportDirectory,
                    testID: ProcessInfo.processInfo.environment["CALORIE_TEST_ID"])
                return try AppDatabase.open(at: url)
            }.value
            let current = clock
            store = LedgerStore(queue: queue, today: .local(current.instant, zone: current.zone))
        } catch Migrations.Failure.untaggedWeights {
            openError = "发现缺少晨晚标签的体重记录，升级已停止。原数据已保留，请先核对标签。"
        } catch {
            openError = "请检查可用空间后重试。"
        }
    }
}
