import SwiftUI

struct FoodEntryNoticeView: View {
    let items: [FoodEntryNotice]
    let dismiss: (UUID) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(items) { item in
                Text(item.text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(item.failure == nil ? LedgerInk.navy : LedgerInk.amber,
                                in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("entry.notice")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task {
                        do { try await Task.sleep(until: item.deadline, clock: .continuous) } catch { return }
                        dismiss(item.id)
                    }
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: items.map(\.id))
    }
}

extension View {
    func entryLoading(_ loading: Bool) -> some View {
        opacity(loading ? 0 : 1)
            .overlay {
                if loading {
                    ProgressView().tint(LedgerInk.blue)
                        .environment(\.isEnabled, true)
                        .accessibilityHidden(true)
                }
            }
    }
}
