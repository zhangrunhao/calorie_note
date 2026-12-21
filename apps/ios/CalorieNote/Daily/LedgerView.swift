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

struct LedgerView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @Environment(FoodSubmission.self) private var submission
    @State private var editing: FoodEntry?
    @State private var panel: DayPanel?
    @State private var weightEditor: WeightEditModel?
    @State private var showingStatistics = false
    @State private var showingData = false

    private var moreMenu: some View {
        let hasNote = session.snapshot?.detail.hasNote == true
        return Menu {
            Button("每日详情", systemImage: "note.text") { openPanel(.details) }
                .disabled(session.snapshot == nil)
                .accessibilityIdentifier("day.details")
            Button("热量统计", systemImage: "chart.xyaxis.line") { showingStatistics = true }
            Button("数据管理", systemImage: "square.and.arrow.up") { showingData = true }
            Menu("其他设置", systemImage: "slider.horizontal.3") {
                Button("热量目标", systemImage: "target") { openPanel(.defaults) }
                    .disabled(session.snapshot == nil)
                    .accessibilityIdentifier("goal.open")
            }.accessibilityIdentifier("settings.other")
        } label: {
            Image(systemName: "ellipsis.circle").font(.title2).foregroundStyle(LedgerInk.blue)
                .overlay(alignment: .topTrailing) {
                    if hasNote { Circle().fill(LedgerInk.blue).frame(width: 7, height: 7).offset(x: 3, y: -3) }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("更多")
        .accessibilityValue(hasNote ? "有当天备注" : "无当天备注")
        .accessibilityIdentifier("ledger.more")
        .padding(.trailing, -10)
    }

    private func openPanel(_ scope: DaySettingsScope) {
        if let snapshot = session.snapshot { panel = DayPanel(snapshot: snapshot, scope: scope) }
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
                .id(session.homeDay)
                .scrollIndicators(.hidden)
            }
            Button(action: session.beginEntry) { Label("记饮食", systemImage: "plus") }
                .buttonStyle(LedgerAction())
                .accessibilityIdentifier("food.open")
                .padding(.vertical, 12)
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: Binding(
            get: { session.entryDay != nil },
            set: { if !$0 { session.finishEntry() } }
        )) {
            FoodEntryView(model: store.makeEntry())
                .presentationDetents([.fraction(0.85)])
                .presentationDragIndicator(.visible)
                .presentationBackground(LedgerInk.paper)
        }
        .navigationDestination(isPresented: $showingStatistics) { StatisticsView(model: store.statistics) }
        .navigationDestination(isPresented: $showingData) { DataView(store: store) }
        .sheet(item: $panel) { DaySettingsView(panel: $0) }
        .sheet(item: $weightEditor) { WeightFormView(model: $0) }
        .sheet(item: $editing) { entry in
            FoodForm(draft: FoodDraft(entry: entry), editingID: entry.id, onCommitted: session.didWrite)
        }
    }

    private func dayContent(_ snapshot: DaySnapshot) -> some View {
        VStack(spacing: 0) {
            CalorieSummaryView(summary: snapshot.summary)
            WeightReadout(entry: snapshot.primaryWeight) {
                weightEditor = WeightEditModel(snapshot: snapshot) { [days = store.days, session] day in
                    try await days.load(day, today: session.today)
                }
            }
            LedgerRows(entries: snapshot.entries) { entry in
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
    let entries: [FoodEntry]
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
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("饮食明细").font(.headline)
                    Text("\(entries.count) 笔").font(.footnote).foregroundStyle(LedgerInk.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text("热量 (kcal)").frame(width: 84, alignment: .trailing)
            }
            .font(.footnote.weight(.semibold))
            .padding(.vertical, 14)
            LedgerInk.navy.frame(height: 1)
            ForEach(entries) { entry in
                Button { onEdit(entry) } label: { row(entry.values) }
                    .buttonStyle(.plain)
                    .accessibilityHint("编辑饮食记录")
                    .accessibilityIdentifier("food.row.\(entry.id.uuidString)")
                if entry.id != entries.last?.id { LedgerInk.line.frame(height: 1) }
            }
        }
    }

    private func row(_ item: FoodValues) -> some View {
        HStack(spacing: 8) {
            Text(item.name ?? "未命名").font(.body.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let kcal = item.kcal {
                    Text(kcal.formatted()).font(.title3.weight(.semibold)).monospacedDigit()
                } else {
                    Text("未填").font(.footnote.bold()).foregroundStyle(LedgerInk.amber)
                        .padding(4).background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }
            }.frame(width: 84, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}
