import Foundation
import GRDB
import SwiftUI

@MainActor @Observable
final class LedgerStore {
    let days: DayRepository
    let templates: TemplateRepository
    let weights: WeightRepository
    let session: LedgerSession
    let statistics: StatisticsModel
    let submission: FoodSubmission
    let restore: RestoreService

    init(queue: DatabaseQueue, today: Day, restored: Bool = false) {
        let food = FoodRepository(queue: queue)
        days = DayRepository(queue: queue, food: food)
        templates = TemplateRepository(queue: queue)
        weights = WeightRepository(queue: queue)
        restore = RestoreService(queue: queue)
        session = LedgerSession(today: today, restored: restored, writes: LedgerWrites(), load: days.load)
        statistics = StatisticsModel(session: session, repository: days)
        submission = FoodSubmission { try await $0.perform(using: food) }
    }

    #if CALORIE_TESTING
    private var failEntryOnce = ProcessInfo.processInfo.environment["CALORIE_FAIL_ENTRY"]
    #endif

    func makeEntry() -> FoodEntryModel {
        let food = days.food
        return FoodEntryModel(session: session, templates: templates,
                              search: ReuseQuery(queue: days.queue).search,
                              save: { draft in
            #if CALORIE_TESTING
            if ProcessInfo.processInfo.environment["CALORIE_SLOW_ENTRY"] == "1" {
                try await Task.sleep(for: .seconds(5))
            }
            if self.failEntryOnce == draft.name {
                self.failEntryOnce = nil
                throw CocoaError(.fileWriteUnknown)
            }
            #endif
            return try await food.save(draft, id: nil)
        }, rise: days.rise)
    }
}

@main
struct CalorieNoteApp: App {
    @State private var openBackup = OpenBackup()
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: LedgerStore?
    @State private var openError: String?
    @State private var attempt = 0
    @State private var opening = false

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
                    ledger(store).id(ObjectIdentifier(store))
                        .onChange(of: scenePhase, initial: true) { _, phase in
                            let enabled = UserDefaults.standard.bool(forKey: HomePreference.autoUpload.currentKey)
                            openBackup.observe(phase, enabled: enabled,
                                               queue: store.days.queue, writes: store.session.writes)
                        }
                } else if let openError {
                    ContentUnavailableView {
                        Label("无法打开本地记录", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(openError)
                    } actions: {
                        Button("重试") {
                            guard !opening else { return }
                            attempt += 1
                            startOpening()
                        }
                    }
                } else {
                    ProgressView("正在打开记录")
                }
            }
            .preferredColorScheme(.light)
            .tint(LedgerInk.blue)
            .task { openIfActive(scenePhase) }
            .onChange(of: scenePhase) { _, phase in
                openIfActive(phase)
                if phase == .active { refreshDay() }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.significantTimeChangeNotification
            )) { _ in refreshDay() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refreshDay() }
        }
    }

    @ViewBuilder private func ledger(_ active: LedgerStore) -> some View {
        let session = active.session
        if session.writes.phase == .uncertain {
            ContentUnavailableView("暂时无法确认恢复结果", systemImage: "lock.trianglebadge.exclamationmark",
                                   description: Text("已暂停写入并保留副本。请重新打开应用，核对账本后再操作。"))
        } else {
            LedgerNavigationView()
                .environment(active)
                .environment(session)
                .environment(active.submission)
                .disabled(session.writes.phase != .ready)
                .task(id: session.revision) { await session.reload() }
                .onChange(of: session.writes.phase) { _, phase in
                    guard phase == .retired, store === active else { return }
                    let current = clock
                    let today = Day.local(current.instant, zone: current.zone)
                    install(LedgerStore(queue: active.days.queue, today: today, restored: true))
                }
                .overlay(alignment: .bottom) {
                    if session.restored, session.snapshot != nil {
                        Text("数据恢复成功").font(.subheadline.bold()).foregroundStyle(.white)
                            .padding(12).background(LedgerInk.navy, in: Capsule()).padding(.bottom, 84)
                            .allowsHitTesting(false).accessibilityIdentifier("restore.success")
                            .task {
                                try? await Task.sleep(for: .seconds(3))
                                if !Task.isCancelled { session.dismissRestoreNotice() }
                            }
                    }
                }
        }
    }

    private func refreshDay() {
        let current = clock
        store?.session.refreshToday(current.instant, zone: current.zone)
    }

    private func install(_ current: LedgerStore) {
        ShortcutExport.shared.attach(queue: current.days.queue, writes: current.session.writes)
        store = current
    }

    private func openIfActive(_ phase: ScenePhase) {
        guard ShortcutExport.shared.shouldOpen(isActive: phase == .active) else { return }
        startOpening()
    }

    private func startOpening() {
        guard store == nil, !opening else { return }
        opening = true
        openError = nil
        ShortcutExport.shared.beginOpening()
        Task {
            await ShortcutExport.shared.waitForColdReads()
            await openDatabase()
        }
    }

    private func openDatabase() async {
        defer {
            opening = false
            if openError != nil { ShortcutExport.shared.block() }
        }
        do {
            #if CALORIE_TESTING
            if attempt == 0 {
                switch ProcessInfo.processInfo.environment["CALORIE_UPGRADE_FAILURE"] {
                case "backup": throw UpgradeFailure.backup
                case "migration": throw UpgradeFailure.migration
                case "untagged": throw Migrations.Failure.untaggedWeights
                default: break
                }
            }
            #endif
            let queue = try await Task.detached(priority: .userInitiated) {
                let url = try StoreLocation.url(
                    root: .applicationSupportDirectory,
                    testID: ProcessInfo.processInfo.environment["CALORIE_TEST_ID"])
                return try AppDatabase.open(at: url)
            }.value
            let current = clock
            install(LedgerStore(queue: queue, today: .local(current.instant, zone: current.zone)))
        } catch UpgradeFailure.backup {
            openError = "无法创建升级前备份，已停止升级。请检查可用空间后重试。"
        } catch UpgradeFailure.migration {
            openError = "数据库升级失败，原数据已保留，请重试。"
        } catch Migrations.Failure.untaggedWeights {
            openError = "发现缺少晨晚标签的体重记录，升级已停止。原数据已保留，请先核对标签。"
        } catch {
            openError = "请检查可用空间后重试。"
        }
    }
}
