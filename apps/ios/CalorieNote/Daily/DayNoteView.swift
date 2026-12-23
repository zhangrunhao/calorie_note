import SwiftUI

struct DayNoteView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @FocusState private var focused: Bool
    @State private var note: String
    @State private var saving = false
    @State private var failed = false
    private let day: Day

    init(snapshot: DaySnapshot) {
        day = snapshot.summary.day
        _note = State(initialValue: snapshot.detail.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LedgerFormHeader(title: "当日备注", cancelID: "note.cancel",
                             hideKeyboard: focused ? { focused = false } : nil)
            LedgerInk.navy.frame(height: 2)
            Text(day.label(today: session.today))
                .font(.subheadline.weight(.medium)).foregroundStyle(LedgerInk.muted)
            TextEditor(text: $note)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .ledgerField()
                .accessibilityLabel("当日备注")
                .accessibilityIdentifier("detail.note")
            if failed { Text("保存失败，请重试。").font(.subheadline).foregroundStyle(.red) }
            Button("保存", action: save)
                .buttonStyle(LedgerAction())
                .accessibilityIdentifier("note.save")
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .interactiveDismissDisabled(saving)
        .disabled(saving)
    }

    private func save() {
        guard !saving else { return }
        let change = DayChange.note(note)
        saving = session.writes.enqueue {
            defer { saving = false }
            do {
                try await store.days.apply(change, on: day)
                session.didWrite(on: nil)
                dismiss()
            } catch {
                failed = true
            }
        }
        failed = !saving
    }
}
