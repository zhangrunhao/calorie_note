import SwiftUI

struct OtherSettingsView: View {
    @Environment(LedgerSession.self) private var session
    @State private var goals: DayPanel?
    @State private var pickingStyle = false
    @State private var notice: UUID?
    @Binding var style: HomeStyle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let snapshot = session.snapshot {
                    let target = snapshot.defaults?.target.map { "\($0.formatted()) kcal" } ?? "未设置"
                    row("热量目标", icon: "target", value: target, id: "goal.open") {
                        goals = DayPanel(snapshot: snapshot, scope: .defaults)
                    }
                    row("首页样式", icon: "rectangle.3.group", value: style.title, id: "style.open") {
                        pickingStyle = true
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("首页预览").font(.headline)
                        Spacer()
                        Text(snapshot.summary.day.label(today: session.today))
                            .font(.subheadline).foregroundStyle(LedgerInk.muted)
                    }
                    .padding(.top, 30).padding(.bottom, 12)
                    CalorieSummaryView(summary: snapshot.summary, style: style, prefix: "preview")
                        .padding(.horizontal, 12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(LedgerInk.blue.opacity(0.2)))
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
        .sheet(item: $goals) { DaySettingsView(panel: $0) }
        .sheet(isPresented: $pickingStyle) {
            HomeStylePickerView(selected: style) { selection in
                style = selection
                notice = UUID()
            }
        }
        .overlay(alignment: .bottom) {
            if let notice {
                Text("已保存首页样式").font(.subheadline.bold()).foregroundStyle(.white)
                    .padding(12).background(LedgerInk.navy, in: Capsule()).padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(2))
                        if !Task.isCancelled { self.notice = nil }
                    }
            }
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
