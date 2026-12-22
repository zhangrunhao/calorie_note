import SwiftUI

struct HomeStylePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @State private var draft: HomeStyle
    private let onSave: (HomeStyle) -> Void

    init(selected: HomeStyle, onSave: @escaping (HomeStyle) -> Void) {
        _draft = State(initialValue: selected)
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            LedgerFormHeader(title: "首页样式", cancelID: "style.cancel", hideKeyboard: nil)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("只更改热量汇总的样式，所有日期共用。")
                        .font(.subheadline).foregroundStyle(LedgerInk.muted)
                    if let actual = session.snapshot?.summary {
                        let example = actual.balance == nil
                        if example {
                            Text("预览使用示例数据").font(.footnote.bold()).foregroundStyle(LedgerInk.amber)
                                .accessibilityIdentifier("style.example")
                        }
                        let summary = example ? sample(on: actual.day) : actual
                        ForEach(HomeStyle.allCases, id: \.self) { style in
                            option(style, summary: summary)
                        }
                    } else {
                        LedgerLoadStatus()
                    }
                }
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            Button("保存样式") {
                onSave(draft)
                dismiss()
            }
            .buttonStyle(LedgerAction())
            .accessibilityIdentifier("style.save")
            .disabled(session.snapshot == nil)
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 22).padding(.top, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .presentationDragIndicator(.visible)
    }

    private func sample(on day: Day) -> DaySummary {
        let facts = DayFacts(day: day, kcals: [1280], target: 1800, delta: 400, mode: .auto)
        return CalorieEngine.evaluate(facts, today: session.today)
    }

    private func option(_ style: HomeStyle, summary: DaySummary) -> some View {
        let selected = style == draft
        let border = RoundedRectangle(cornerRadius: 16)
        return Button { draft = style } label: {
            VStack(spacing: 0) {
                HStack {
                    Text(style.title).font(.headline)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(selected ? LedgerInk.blue : LedgerInk.muted)
                }
                .padding(.top, 14)
                CalorieSummaryView(summary: summary, style: style, prefix: "option.\(style.rawValue)")
            }
            .padding(.horizontal, 14)
            .background(selected ? LedgerInk.blue.opacity(0.06) : .white, in: border)
            .overlay(border.strokeBorder(LedgerInk.blue.opacity(selected ? 1 : 0.2), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityValue(reading(summary))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("style.\(style.rawValue)")
    }

    private func reading(_ summary: DaySummary) -> String {
        guard let known = summary.known, let balance = summary.balance, let target = summary.target else { return "" }
        let difference = "\(balance < 0 ? "超出" : "剩余") \(abs(balance).formatted()) kcal"
        return ["已摄入 \(known.formatted()) kcal", difference, "目标 \(target.formatted()) kcal", summary.level?.title]
            .compactMap { $0 }.joined(separator: "，")
    }
}
