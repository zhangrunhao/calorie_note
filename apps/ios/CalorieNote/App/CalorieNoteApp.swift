import Foundation
import GRDB
import SwiftUI

@main
struct CalorieNoteApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: LedgerSession?
    @State private var submission: FoodSubmission?
    @State private var makeEntry: (@MainActor () -> FoodEntryModel)?
    @State private var failed = false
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
                if let session, let submission, let makeEntry {
                    NavigationStack {
                        LedgerView(makeEntry: makeEntry)
                    }
                    .environment(session)
                    .environment(submission)
                    .task(id: session.revision) { await session.reload() }
                } else if failed {
                    ContentUnavailableView {
                        Label("无法打开本地记录", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("请检查可用空间后重试。")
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
        session?.refreshToday(current.instant, zone: current.zone)
    }

    private func openDatabase() async {
        guard session == nil else { return }
        failed = false
        do {
            let queue = try await Task.detached(priority: .userInitiated) {
                let url = try StoreLocation.url(
                    root: .applicationSupportDirectory,
                    testID: ProcessInfo.processInfo.environment["CALORIE_TEST_ID"])
                return try AppDatabase.open(at: url)
            }.value
            let food = FoodRepository(queue: queue)
            let days = DayRepository(queue: queue, food: food)
            let current = clock
            let session = LedgerSession(today: .local(current.instant, zone: current.zone), load: days.load)
            self.session = session
            submission = FoodSubmission { try await $0.perform(using: food) }
            makeEntry = {
                FoodEntryModel(session: session, templates: TemplateRepository(queue: queue),
                               search: ReuseQuery(queue: queue).search,
                               save: { try await food.save($0, id: nil) }, rise: days.rise)
            }
        } catch {
            failed = true
        }
    }
}
