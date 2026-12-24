import SwiftUI

struct WeightFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @Environment(LedgerStore.self) private var store
    @Bindable var model: WeightEditModel
    @State private var saving = false
    @State private var changed = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            LedgerFormHeader(title: model.expected == nil ? "记录体重" : "修改体重", cancelID: "weight.cancel",
                             hideKeyboard: focused ? { focused = false } : nil)
            LedgerInk.line.frame(height: 1)
            ScrollView {
                VStack(spacing: 14) {
                    Text("体重（公斤）").font(.subheadline).foregroundStyle(LedgerInk.muted)
                    TextField("0", text: $model.kilograms)
                        .keyboardType(.decimalPad).focused($focused)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 60, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(LedgerInk.blue)
                        .accessibilityLabel("体重，公斤").accessibilityIdentifier("weight.kg")
                        .disabled(model.loading || model.loadFailed || changed)
                    if !changed, !model.loading, !model.loadFailed, let previous = model.previousWeight {
                        comparisonRow(previous)
                    }
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<41, id: \.self) { tick in
                            LedgerInk.blue.opacity(0.55).frame(width: 1, height: tick % 5 == 0 ? 14 : 8)
                                .frame(maxWidth: .infinity)
                        }
                    }.accessibilityHidden(true)
                    Text("最多两位小数").font(.footnote).foregroundStyle(LedgerInk.muted)
                }.padding(.vertical, 20)
            }.scrollDismissesKeyboard(.interactively)
            if model.loading {
                ProgressView()
            } else if model.loadFailed || changed {
                Text(changed ? "体重已变动，请重新读取后核对。" : "体重读取失败。")
                    .font(.subheadline).foregroundStyle(.red)
                Button("重新读取", action: reload).frame(minHeight: 44)
            } else if let error {
                Text(error).font(.subheadline).foregroundStyle(.red)
            }
            Button("保存体重", action: save)
                .buttonStyle(LedgerAction()).accessibilityIdentifier("weight.save")
                .disabled(!model.canSave || changed)
                .padding(.vertical, 12)
        }
        .padding(.horizontal, 22).padding(.top, 18)
        .foregroundStyle(LedgerInk.navy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weight.form")
        .presentationBackground(LedgerInk.paper)
        .presentationDetents([.fraction(0.55), .large])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
        .disabled(saving).interactiveDismissDisabled(saving)
    }

    private func comparisonRow(_ previous: Decimal) -> some View {
        let value = previous.formatted(.number.precision(.fractionLength(0...2)))
        return HStack {
            Text("上周均值 \(value) kg").foregroundStyle(LedgerInk.muted)
                .accessibilityIdentifier("weight.previous")
            if let comparison = model.comparison {
                WeightComparisonView(comparison: comparison).fontWeight(.semibold)
                    .accessibilityIdentifier("weight.comparison")
            }
        }.font(.subheadline)
    }

    private func reload() {
        Task {
            changed = false
            error = nil
            await model.reload()
        }
    }

    private func save() {
        guard !saving, model.canSave, !changed else { return }
        guard let grams = try? WeightEntry.parseGrams(model.kilograms) else {
            error = "请输入大于 0 的体重，最多两位小数。"
            return
        }
        error = nil
        let day = model.day
        let expected = model.expected
        saving = session.writes.enqueue {
            defer { saving = false }
            do {
                let saved = try await store.weights.save(day: day, grams: grams, expected: expected)
                session.didWrite(on: saved.day)
                dismiss()
            } catch WeightRepository.Failure.changed {
                changed = true
            } catch {
                self.error = "体重保存失败，请重试。"
            }
        }
        if !saving { error = "暂时无法保存体重，请稍后重试。" }
    }
}
