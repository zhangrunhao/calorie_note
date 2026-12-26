import SwiftUI

enum LedgerInk {
    static let paper = Color(red: 252/255, green: 251/255, blue: 246/255)
    static let navy = Color(red: 23/255, green: 35/255, blue: 57/255)
    static let blue = Color(red: 30/255, green: 72/255, blue: 170/255)
    static let muted = Color(red: 83/255, green: 94/255, blue: 112/255)
    static let line = Color(red: 212/255, green: 216/255, blue: 218/255)
    static let amber = Color(red: 156/255, green: 64/255, blue: 18/255)
    static let display = Font.custom("STSongti-SC-Bold", size: 33, relativeTo: .largeTitle)
}

struct LedgerAction: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(.white)
            .background(LedgerInk.blue, in: RoundedRectangle(cornerRadius: 10))
            .opacity(isEnabled ? 1 : 0.43)
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

// The scrolling view is replaced at midnight. A presented sheet keeps the day it opened on.
private struct DailySheet: Identifiable {
    enum Kind { case note, settings, sleep }
    let id = UUID()
    let kind: Kind
    let snapshot: DaySnapshot
}

struct LedgerNavigationView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @State private var entry: FoodEntryModel?
    @State private var atHome = true

    private enum Route: Hashable { case search, form(UUID) }

    private var path: Binding<[Route]> {
        Binding {
            guard let entry, session.entryFlow === entry.flow else { return [] }
            if let form = entry.flow.form { return [.search, .form(form.id)] }
            return [.search]
        } set: { routes in
            // SwiftUI commits the shorter path only after a completed back gesture.
            guard let entry, session.entryFlow === entry.flow, !entry.isSaving else { return }
            if routes.isEmpty {
                session.finishEntry()
            } else if routes == [.search], let form = entry.flow.form {
                entry.flow.cancelForm(id: form.id)
                entry.dismissFavoriteMessage()
            }
        }
    }

    var body: some View {
        NavigationStack(path: path) {
            LedgerView {
                guard session.entryFlow == nil else { return }
                entry = store.makeEntry()
            }
            .onAppear {
                atHome = true
                if session.entryFlow == nil { entry = nil }
            }
            .onDisappear { atHome = false }
            .navigationDestination(for: Route.self) { route in
                if let entry {
                    switch route {
                    case .search: FoodEntryView(model: entry)
                    case .form(let id):
                        if let form = entry.flow.form, form.id == id {
                            FoodForm(form: form, model: entry).id(id)
                        }
                    }
                }
            }
        }
        // Timers live above the navigation destinations, including while the home page is hidden.
        .overlay(alignment: .bottom) {
            FoodEntryNoticeView(items: session.homeNotices, dismiss: session.dismissHomeNotice)
                .padding(.bottom, 72)
                .opacity(atHome && session.entryFlow == nil ? 1 : 0)
            if let flow = session.entryFlow {
                FoodEntryNoticeView(items: flow.notices.items, dismiss: flow.notices.dismiss)
                    .padding(.bottom, flow.form == nil ? 0 : 76)
            }
        }
    }
}

struct LedgerView: View {
    let beginEntry: () -> Void
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @Environment(FoodSubmission.self) private var submission
    @State private var editing: FoodEntry?
    @State private var panel: DailySheet?
    @State private var weightEditor: WeightEditModel?
    @State private var showingStatistics = false
    @State private var showingData = false
    @State private var showingSettings = false
    @State private var visibleMeal: UUID?
    @AppStorage(HomePreference.style.currentKey) private var savedStyle = HomeStyle.fallback.rawValue
    @AppStorage(HomePreference.sleep.currentKey) private var showSleep = true

    private var style: Binding<HomeStyle> {
        Binding(get: { HomeStyle.resolve(savedStyle) }, set: { savedStyle = $0.rawValue })
    }

    private var moreMenu: some View {
        let hasNote = session.snapshot?.detail.hasNote == true
        return Menu {
            Button(hasNote ? "查看备注" : "写备注", systemImage: "square.and.pencil") {
                if let snapshot = session.snapshot { panel = DailySheet(kind: .note, snapshot: snapshot) }
            }
            .disabled(session.snapshot == nil)
            .accessibilityIdentifier("day.note")
            Button("当日设置", systemImage: "calendar") {
                if let snapshot = session.snapshot { panel = DailySheet(kind: .settings, snapshot: snapshot) }
            }
            .disabled(session.snapshot == nil)
            .accessibilityIdentifier("day.settings")
            Button("热量统计", systemImage: "chart.xyaxis.line") { showingStatistics = true }
            Button("数据管理", systemImage: "square.and.arrow.up") { showingData = true }
            Button("其他设置", systemImage: "slider.horizontal.3") { showingSettings = true }
                .accessibilityIdentifier("settings.other")
        } label: {
            Image(systemName: "ellipsis.circle").font(.title2).foregroundStyle(LedgerInk.blue)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("更多")
        .accessibilityIdentifier("ledger.more")
        .padding(.trailing, -10)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                DayBar(selection: Binding(get: { session.homeDay }, set: session.select), today: session.today)
                Spacer(minLength: 0)
                moreMenu
            }.padding(.vertical, 8)
            Rectangle().frame(height: 2)
            GeometryReader { viewport in
                ScrollView {
                    if let snapshot = session.snapshot {
                        dayContent(snapshot)
                            .frame(minHeight: viewport.size.height, alignment: .top)
                    } else {
                        LedgerLoadStatus()
                    }
                }
                .scrollPosition(id: $visibleMeal)
                .id(session.homeDay)
                .onChange(of: session.homeDay) { visibleMeal = nil }
                .scrollIndicators(.hidden)
            }
            Button(action: beginEntry) { Label("记饮食", systemImage: "plus") }
                .buttonStyle(LedgerAction())
                .accessibilityIdentifier("food.open")
                .padding(.vertical, 12)
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .navigationTitle("首页")
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showingStatistics) { StatisticsView(model: store.statistics) }
        .navigationDestination(isPresented: $showingData) { DataView(store: store) }
        .navigationDestination(isPresented: $showingSettings) {
            OtherSettingsView(style: style, showSleep: $showSleep)
        }
        .sheet(item: $panel) { sheet in
            switch sheet.kind {
            case .note: DayNoteView(snapshot: sheet.snapshot)
            case .settings: DaySettingsView(snapshot: sheet.snapshot)
            case .sleep: SleepPickerView(snapshot: sheet.snapshot)
            }
        }
        .sheet(item: $weightEditor) { WeightFormView(model: $0) }
        .sheet(item: $editing) { entry in
            FoodForm(draft: FoodDraft(entry: entry), editingID: entry.id, onCommitted: session.didWrite)
        }
    }

    private func dayContent(_ snapshot: DaySnapshot) -> some View {
        VStack(spacing: 0) {
            CalorieSummaryView(summary: snapshot.summary, style: style.wrappedValue, prefix: "day")
            DailyMetricsView(snapshot: snapshot, showSleep: showSleep) {
                weightEditor = WeightEditModel(snapshot: snapshot) { [days = store.days, session] day in
                    try await days.load(day, today: session.today)
                }
            } editSleep: {
                panel = DailySheet(kind: .sleep, snapshot: snapshot)
            }
            LedgerRows(entries: snapshot.entries, target: snapshot.summary.target) { entry in
                submission.prepare()
                editing = entry
            }
        }
    }
}

struct LedgerLoadStatus: View {
    @Environment(LedgerSession.self) private var session

    var body: some View {
        if let error = session.readError {
            VStack {
                Text(error)
                Button("重新加载") { Task { await session.reload() } }
                    .buttonStyle(.bordered)
            }.padding(.vertical)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical)
        }
    }
}

struct LedgerRows: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let entries: [FoodEntry]
    let target: Int64?
    let onEdit: (FoodEntry) -> Void

    var body: some View {
        if entries.isEmpty {
            emptyState
        } else {
            table
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "fork.knife")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(LedgerInk.blue)
                .padding(24)
                .background(LedgerInk.blue.opacity(0.06), in: Circle())
                .overlay(Circle().inset(by: 6).stroke(LedgerInk.blue.opacity(0.18)))
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            Text("这天还没有饮食记录").font(.headline)
            Text("可以先记食物名称，热量稍后再补")
                .font(.subheadline).foregroundStyle(LedgerInk.muted)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var table: some View {
        LazyVStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("饮食明细").font(.headline).foregroundStyle(LedgerInk.navy)
                Text("\(entries.count) 笔")
                Spacer(minLength: 0)
                Text("热量 (kcal)").multilineTextAlignment(.trailing)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(LedgerInk.muted)
            .padding(.horizontal, 8).padding(.top, 20).padding(.bottom, 6)
            ForEach(entries) { entry in
                Button { onEdit(entry) } label: {
                    row(entry.values)
                }
                .buttonStyle(.plain)
                .accessibilityHint("编辑饮食记录")
                .accessibilityIdentifier("food.row.\(entry.id.uuidString)")
            }
        }
        .scrollTargetLayout()
    }

    private func row(_ item: FoodValues) -> some View {
        let energy = item.kcal?.formatted()
        let stacked = typeSize.isAccessibilitySize || (energy?.count ?? 0) > 7
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 6))
                             : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Text(item.name ?? "未命名").font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let energy {
                    Text(energy).font(.title3.weight(.semibold)).monospacedDigit()
                        .accessibilityLabel("\(energy) kcal")
                } else {
                    Text("未填").font(.footnote.bold()).foregroundStyle(LedgerInk.amber)
                        .accessibilityLabel("热量未填")
                }
            }
            .multilineTextAlignment(.trailing)
            .layoutPriority(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .frame(minHeight: 56)
        .background {
            if let share = MealShare(kcal: item.kcal, target: target) {
                MealMarkerView(share: share, stacked: stacked)
            }
        }
        .contentShape(Rectangle())
    }
}
