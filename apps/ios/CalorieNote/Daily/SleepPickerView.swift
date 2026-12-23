import SwiftUI

struct SleepPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    let snapshot: DaySnapshot
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 8) {
            LedgerFormHeader(title: "昨晚睡眠", cancelID: "sleep.cancel", hideKeyboard: nil)
            ScrollView {
                VStack(spacing: 0) {
                    Text(snapshot.summary.day.label(today: session.today))
                        .font(.subheadline).foregroundStyle(LedgerInk.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("sleep.day")
                    ForEach((1...5).reversed(), id: \.self) { quality in
                        let selected = quality == snapshot.detail.sleep
                        Button { save(quality) } label: {
                            HStack {
                                Text(DayDetail.sleepLabels[quality])
                                Spacer()
                                if selected { Image(systemName: "checkmark").foregroundStyle(LedgerInk.blue) }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("sleep.\(quality)")
                        Divider()
                    }
                    if snapshot.detail.sleep != nil {
                        Button("清除记录", role: .destructive) { save(nil) }
                            .foregroundStyle(.red).frame(minHeight: 48)
                            .accessibilityIdentifier("sleep.clear")
                    }
                }
            }
            if failed {
                Text("睡眠保存失败，请重试。").font(.subheadline).foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 22).padding(.top, 18)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .disabled(saving).interactiveDismissDisabled(saving)
    }

    private func save(_ quality: Int?) {
        guard !saving else { return }
        let day = snapshot.summary.day
        failed = false
        saving = session.writes.enqueue {
            defer { saving = false }
            do {
                try await store.days.apply(.sleep(quality), on: day)
                session.didWrite(on: day)
                dismiss()
            } catch {
                failed = true
            }
        }
        if !saving { failed = true }
    }
}
