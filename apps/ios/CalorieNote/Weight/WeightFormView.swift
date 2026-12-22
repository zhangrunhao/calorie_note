import SwiftUI

struct WeightReadout: View {
    let entry: WeightEntry?
    let edit: () -> Void

    var body: some View {
        let title = Text("体重").font(.headline).fixedSize()
        let pencil = Image(systemName: "pencil").foregroundStyle(LedgerInk.blue)
        let outline = RoundedRectangle(cornerRadius: 16)
        return Button(action: edit) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    HStack(spacing: 12) { title; ticks }.frame(maxWidth: .infinity)
                    reading.fixedSize()
                    HStack(spacing: 12) { ticks.rotationEffect(.degrees(180)); pencil }
                        .frame(maxWidth: .infinity)
                }
                VStack(spacing: 8) {
                    HStack { title; Spacer(); pencil }
                    reading
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(.white, in: outline)
            .overlay(outline.strokeBorder(LedgerInk.blue.opacity(0.2)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("体重")
        .accessibilityValue(entry.map { "\($0.kilograms) kg" } ?? "点击记录")
        .accessibilityIdentifier("weight.open")
    }

    @ViewBuilder private var reading: some View {
        if let entry {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(entry.kilograms).font(.title2.bold()).monospacedDigit()
                Text("kg").font(.footnote.bold()).foregroundStyle(LedgerInk.muted).fixedSize()
            }
        } else {
            Text("点击记录").font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
        }
    }

    private var ticks: some View {
        HStack(spacing: 0) {
            ForEach(1...9, id: \.self) { index in
                LedgerInk.blue.opacity(Double(index) * 0.075)
                    .frame(width: 1, height: 15).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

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
            DayBar(selection: Binding(get: { model.day }, set: select), today: session.today, context: "weight")
                .padding(.vertical, 6)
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
                Button("重新读取") { select(model.day) }.frame(minHeight: 44)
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
        .presentationBackground(LedgerInk.paper)
        .presentationDetents([.fraction(0.55), .large])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
        .disabled(saving).interactiveDismissDisabled(saving)
    }

    private func select(_ day: Day) {
        Task {
            changed = false
            error = nil
            await model.select(day)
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
    }
}
