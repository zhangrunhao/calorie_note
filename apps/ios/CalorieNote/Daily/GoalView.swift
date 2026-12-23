import SwiftUI

struct GoalView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @FocusState private var focused: Bool
    @State private var input: String
    @State private var confirming = false
    @State private var saving = false
    @State private var failed = false

    init(editor: GoalEditor) {
        _input = State(initialValue: editor.target.map(String.init) ?? "")
    }

    var body: some View {
        VStack(spacing: 12) {
            LedgerFormHeader(title: "每日热量目标", cancelID: "goal.cancel",
                             hideKeyboard: focused ? { focused = false } : nil)
            LedgerInk.navy.frame(height: 2)
            ScrollView {
                VStack(spacing: 18) {
                    HStack(alignment: .firstTextBaseline) {
                        TextField("", text: $input)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .font(.largeTitle.bold().monospacedDigit())
                            .focused($focused)
                            .accessibilityLabel("每日热量目标 (kcal)")
                            .accessibilityIdentifier("goal.default")
                        Text("kcal").foregroundStyle(LedgerInk.muted)
                    }
                    .padding(.vertical, 8).ledgerField().frame(maxWidth: 280)
                    if failed { Text("保存失败，请重试。").font(.subheadline).foregroundStyle(.red) }
                    let target = GoalChange.validTarget(input)
                    Button("保存") {
                        if let target { commit(.save(target)) }
                    }
                    .buttonStyle(LedgerAction())
                    .disabled(target == nil)
                    .accessibilityIdentifier("goal.save")
                    if let snapshot = session.snapshot {
                        if GoalEditor.activeTarget(in: snapshot, today: session.today) != nil {
                            Button("取消热量目标", role: .destructive) { confirming = true }
                                .foregroundStyle(.red).frame(minHeight: 44)
                        }
                    } else if !saving {
                        LedgerLoadStatus()
                    }
                }
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 22).padding(.top, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .onAppear { focused = true }
        .interactiveDismissDisabled(saving)
        .disabled(saving)
        .alert("确认取消热量目标？", isPresented: $confirming) {
            Button("保留目标", role: .cancel) {}
            Button("确认取消", role: .destructive) { commit(.cancel) }
        } message: {
            Text("从今天起生效，不影响历史记录。")
        }
    }

    private func commit(_ change: GoalChange) {
        guard !saving else { return }
        let today = session.today
        saving = session.writes.enqueue {
            defer { saving = false }
            do {
                try await store.days.changeGoal(change, today: today)
                session.didWrite(on: nil)
                dismiss()
            } catch {
                failed = true
            }
        }
        failed = !saving
    }
}
