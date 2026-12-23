import SwiftUI

struct DaySettingsView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @State private var goals: GoalEditor?
    @State private var pendingExclusion: Bool?
    @State private var failed = false
    @State private var pinned: (revision: Int, snapshot: DaySnapshot?)?
    @State private var retry = 0
    private let day: Day

    init(snapshot: DaySnapshot) {
        day = snapshot.summary.day
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LedgerFormHeader(title: "当日设置", cancelID: "settings.cancel", hideKeyboard: nil)
            LedgerInk.navy.frame(height: 2)
            Text(day.label(today: session.today))
                .font(.subheadline.weight(.medium)).foregroundStyle(LedgerInk.muted)
            ScrollView {
                if session.homeDay == day {
                    if let snapshot = session.snapshot {
                        rows(snapshot)
                    } else {
                        LedgerLoadStatus()
                    }
                } else {
                    pinnedRows
                }
            }
        }
        .padding(.horizontal, 22).padding(.top, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .interactiveDismissDisabled(pendingExclusion != nil)
        .disabled(pendingExclusion != nil)
        .sheet(item: $goals) { GoalView(editor: $0) }
    }

    // The home snapshot can follow midnight while the sheet stays on its original day.
    private var pinnedRows: some View {
        let revision = session.revision
        return VStack {
            if let pinned, pinned.revision == revision {
                if let snapshot = pinned.snapshot {
                    rows(snapshot)
                } else {
                    Text("读取失败，请重新加载。")
                    Button("重新加载") { retry += 1 }.buttonStyle(.bordered)
                }
            } else {
                ProgressView()
            }
        }
        .task(id: [revision, retry]) {
            let snapshot = try? await store.days.load(day, today: session.today)
            guard !Task.isCancelled, revision == session.revision else { return }
            pinned = (revision, snapshot)
        }
    }

    private func rows(_ snapshot: DaySnapshot) -> some View {
        let target = snapshot.summary.target.map { "\($0.formatted()) kcal" } ?? "未设置"
        let excluded = snapshot.detail.mode == .exclude
        return VStack(spacing: 0) {
            if day < session.today {
                LabeledContent("当日目标", value: target).frame(minHeight: 62)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("当日目标")
                    .accessibilityValue(target)
                    .accessibilityIdentifier("day.target")
            } else {
                Button {
                    goals = GoalEditor(snapshot: snapshot, today: session.today)
                } label: {
                    HStack {
                        LabeledContent("当日目标", value: target)
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(LedgerInk.muted)
                    }
                    .frame(minHeight: 62).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("当日目标")
                .accessibilityValue(target)
                .accessibilityIdentifier("day.target")
            }
            LedgerInk.line.frame(height: 1)
            Toggle("不计入平均热量", isOn: Binding(get: { pendingExclusion ?? excluded }, set: saveExclusion))
                .tint(LedgerInk.blue)
                .frame(minHeight: 62)
                .accessibilityIdentifier("day.exclude")
            if failed { Text("保存失败，请重试。").font(.subheadline).foregroundStyle(.red) }
        }
    }

    private func saveExclusion(_ excluded: Bool) {
        guard pendingExclusion == nil else { return }
        pendingExclusion = excluded
        failed = false
        guard session.writes.enqueue({
            defer { pendingExclusion = nil }
            do {
                try await store.days.apply(.mode(excluded ? .exclude : .auto), on: day)
                session.didWrite(on: nil)
            } catch {
                failed = true
            }
        }) else {
            pendingExclusion = nil
            failed = true
            return
        }
    }
}
