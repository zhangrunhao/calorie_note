import SwiftUI

struct HomeStylePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selected: HomeStyle

    private static let example: DaySummary = {
        let day = Day.local(.init(timeIntervalSinceReferenceDate: 0), zone: .gmt)
        let facts = DayFacts(day: day, kcals: [1560], target: 2200, delta: 600, mode: .auto)
        return CalorieEngine.evaluate(facts, today: day)
    }()

    var body: some View {
        VStack(spacing: 0) {
            LedgerFormHeader(title: "首页样式", cancelID: "style.cancel", hideKeyboard: nil)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(HomeStyle.allCases, id: \.self) { style in
                        option(style, summary: Self.example)
                    }
                }
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 22).padding(.top, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .presentationDragIndicator(.visible)
    }

    private func option(_ style: HomeStyle, summary: DaySummary) -> some View {
        let isSelected = style == selected
        let border = RoundedRectangle(cornerRadius: 16)
        return Button {
            selected = style
            dismiss()
        } label: {
            VStack(spacing: 0) {
                HStack {
                    Text(style.title).font(.headline)
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(isSelected ? LedgerInk.blue : LedgerInk.muted)
                }
                .padding(.top, 14)
                CalorieSummaryView(summary: summary, style: style, prefix: "option.\(style.rawValue)")
            }
            .padding(.horizontal, 14)
            .background(isSelected ? LedgerInk.blue.opacity(0.06) : .white, in: border)
            .overlay(border.strokeBorder(LedgerInk.blue.opacity(isSelected ? 1 : 0.2), lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityValue(reading(summary))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("style.\(style.rawValue)")
    }

    private func reading(_ summary: DaySummary) -> String {
        guard let known = summary.known, let balance = summary.balance else { return "" }
        let difference = "\(balance < 0 ? "超出" : "剩余") \(abs(balance).formatted()) kcal"
        return ["已摄入 \(known.formatted()) kcal", difference, summary.level?.title]
            .compactMap { $0 }.joined(separator: "，")
    }
}
