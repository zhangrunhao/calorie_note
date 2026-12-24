import SwiftUI

struct OtherSettingsView: View {
    @Environment(LedgerSession.self) private var session
    @State private var goals: GoalEditor?
    @State private var pickingStyle = false
    @Binding var style: HomeStyle
    @Binding var showSleep: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let snapshot = session.snapshot {
                    let target = snapshot.todayTarget.map { "\($0.formatted()) kcal" } ?? "未设置"
                    row("热量目标", icon: "target", value: target, id: "goal.open") {
                        goals = GoalEditor(snapshot: snapshot, today: session.today)
                    }
                    row("首页样式", icon: "rectangle.3.group", value: style.title, id: "style.open") {
                        pickingStyle = true
                    }
                    Toggle(isOn: $showSleep) {
                        HStack(spacing: 10) {
                            Image(systemName: "moon.stars").foregroundStyle(LedgerInk.blue).frame(width: 22)
                                .accessibilityHidden(true)
                            Text("显示昨晚睡眠").font(.headline)
                        }
                    }
                    .frame(minHeight: 62)
                    .accessibilityIdentifier("sleep.show")
                } else {
                    LedgerLoadStatus()
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 12)
        }
        .foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .navigationTitle("其他设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $goals) { GoalView(editor: $0) }
        .sheet(isPresented: $pickingStyle) {
            HomeStylePickerView(selected: $style)
        }
    }

    private func row(_ title: String, icon: String, value: String, id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(LedgerInk.blue).frame(width: 22)
                Text(title).font(.headline)
                Spacer(minLength: 0)
                Text(value).font(.subheadline).foregroundStyle(LedgerInk.muted)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(LedgerInk.muted)
            }
            .padding(.vertical, 10).frame(minHeight: 62)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { LedgerInk.line.frame(height: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityIdentifier(id)
    }
}
