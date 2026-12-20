import SwiftUI

enum LedgerInk {
    static let paper = Color(red: 252/255, green: 251/255, blue: 246/255)
    static let navy = Color(red: 23/255, green: 35/255, blue: 57/255)
    static let blue = Color(red: 30/255, green: 72/255, blue: 170/255)
    static let muted = Color(red: 83/255, green: 94/255, blue: 112/255)
    static let line = Color(red: 212/255, green: 216/255, blue: 218/255)
    static let amber = Color(red: 156/255, green: 64/255, blue: 18/255)
    static let display = Font.custom("STSongti-SC-Bold", size: 38, relativeTo: .largeTitle)
}

struct LedgerAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(.white)
            .background(LedgerInk.blue, in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

struct LedgerView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @Environment(FoodSubmission.self) private var submission
    @State private var editing: FoodEntry?
    @State private var panel: DayPanel?
    @State private var weightDraft: WeightDraft?
    @State private var showingStatistics = false
    @State private var showingData = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(session.homeDay.relativeTitle(today: session.today)).font(LedgerInk.display)
                Spacer()
                let hasNote = session.snapshot?.detail.hasNote == true
                Button {
                    if let snapshot = session.snapshot { panel = DayPanel(snapshot: snapshot, goals: false) }
                } label: {
                    Label {
                        Text("每日详情")
                    } icon: {
                        Image(systemName: "note.text")
                            .overlay(alignment: .topTrailing) {
                                if hasNote { Circle().frame(width: 7, height: 7).offset(x: 3, y: -3) }
                            }
                    }
                    .font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
                    .frame(minHeight: 44)
                }
                .disabled(session.snapshot == nil)
                .accessibilityIdentifier("day.details")
                .accessibilityValue(hasNote ? "有当天备注" : "无当天备注")
                Menu {
                    Button("热量统计", systemImage: "chart.xyaxis.line") { showingStatistics = true }
                    Button("数据管理", systemImage: "square.and.arrow.up") { showingData = true }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(LedgerInk.blue)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("更多").accessibilityIdentifier("ledger.more")
                .padding(.trailing, -10)
            }.padding(.top, 14)
            DayBar(selection: Binding(get: { session.homeDay }, set: session.select), today: session.today)
                .padding(.vertical, 5)
            Rectangle().frame(height: 2)
            ScrollView {
                if let snapshot = session.snapshot {
                    LedgerRows(entries: snapshot.entries) { entry in
                        submission.prepare()
                        editing = entry
                    }
                    CalorieSummaryView(summary: snapshot.summary, onSetGoal: {
                        panel = DayPanel(snapshot: snapshot, goals: true)
                    })
                    WeightReadout(entries: snapshot.weights)
                } else {
                    LedgerLoadStatus()
                }
            }
            .id(session.homeDay)
            .scrollIndicators(.hidden)
            HStack(spacing: 14) {
                Button {
                    if let snapshot = session.snapshot {
                        weightDraft = WeightDraft(day: snapshot.summary.day, tag: snapshot.defaultWeightTag)
                    }
                } label: {
                    Label("记体重", systemImage: "scalemass")
                        .font(.headline).foregroundStyle(LedgerInk.blue)
                        .padding(.horizontal, 22).frame(minHeight: 52)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LedgerInk.blue))
                }
                .disabled(session.snapshot == nil)
                .accessibilityIdentifier("weight.open")
                Button(action: session.beginEntry) { Label("记饮食", systemImage: "plus") }
                    .buttonStyle(LedgerAction())
                    .accessibilityIdentifier("food.open")
            }.padding(.vertical, 12)
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: Binding(
            get: { session.entryDay != nil },
            set: { if !$0 { session.finishEntry() } }
        )) { FoodEntryView(model: store.makeEntry()) }
        .navigationDestination(isPresented: $showingStatistics) { StatisticsView(model: store.statistics) }
        .navigationDestination(isPresented: $showingData) { DataView(store: store) }
        .sheet(item: $panel) { DaySettingsView(panel: $0) }
        .sheet(item: $weightDraft) { WeightFormView(draft: $0) }
        .sheet(item: $editing) { entry in
            FoodForm(draft: FoodDraft(entry: entry), editingID: entry.id, onCommitted: session.didWrite)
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
    var onEdit: ((FoodEntry) -> Void)?

    var body: some View {
        LazyVStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("饮食明细").font(.headline)
                    Text("\(entries.count) 笔").font(.footnote).foregroundStyle(LedgerInk.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text("份量").frame(width: 72, alignment: .trailing)
                Text("热量 (kcal)").frame(width: 84, alignment: .trailing)
            }
            .font(.footnote.weight(.semibold))
            .padding(.vertical, 14)
            LedgerInk.line.frame(height: 1)
            if entries.isEmpty {
                Text("这天还没有饮食记录")
                    .font(.subheadline)
                    .foregroundStyle(LedgerInk.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 32)
            }
            ForEach(entries) { entry in
                if let onEdit {
                    Button { onEdit(entry) } label: { row(entry.values) }
                        .buttonStyle(.plain)
                        .accessibilityHint("编辑饮食记录")
                        .accessibilityIdentifier("food.row.\(entry.id.uuidString)")
                } else {
                    row(entry.values).accessibilityElement(children: .combine)
                }
                if entry.id != entries.last?.id { LedgerInk.line.frame(height: 1) }
            }
        }
    }

    private func row(_ item: FoodValues) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name ?? "未命名").font(.body.weight(.semibold))
                let detail = [item.category?.title == item.name ? nil : item.category?.title, item.note]
                    .compactMap { $0 }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(LedgerInk.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(item.portion ?? "—")
                .font(.subheadline)
                .foregroundStyle(LedgerInk.muted)
                .frame(width: 72, alignment: .trailing)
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
        .frame(minHeight: 62)
        .contentShape(Rectangle())
    }
}
