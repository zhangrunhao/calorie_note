import SwiftUI

struct WeightReadout: View {
    let entries: [WeightEntry]

    var body: some View {
        HStack(spacing: 18) {
            value(.morning)
            Divider()
            value(.night)
        }
        .padding(.vertical, 16)
        .overlay(alignment: .top) { LedgerInk.line.frame(height: 1) }
    }

    private func value(_ tag: WeightTag) -> some View {
        let entry = entries.first { $0.tag == tag }
        return VStack(alignment: .leading, spacing: 8) {
            Label(tag.title, systemImage: tag == .morning ? "sun.max" : "moon")
                .font(.subheadline).foregroundStyle(LedgerInk.blue)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(entry?.kilograms ?? "未记录")
                    .font(entry == nil ? .headline : .title2.bold()).monospacedDigit()
                    .foregroundStyle(entry == nil ? LedgerInk.muted : LedgerInk.navy)
                    .accessibilityIdentifier("\(tag.rawValue).kg")
                if entry != nil { Text("kg").font(.subheadline) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WeightDraft: Identifiable {
    let id = UUID()
    var day: Day
    var tag: WeightTag
    var kilograms = ""
}

struct WeightFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @Environment(LedgerStore.self) private var store
    @State var draft: WeightDraft
    @State private var conflict: WeightEntry?
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("记录体重").font(.custom("STSongti-SC-Bold", size: 29, relativeTo: .title2))
                Spacer()
                Button("取消") { dismiss() }
                    .font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
                    .frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("weight.cancel")
            }
            DayBar(selection: $draft.day, today: session.today, context: "weight")
            LedgerInk.navy.frame(height: 2)
            ScrollView {
                VStack(spacing: 14) {
                    Text(draft.day == session.today ? "本次体重" : "记入 \(draft.day.label(today: session.today))")
                        .font(.headline).foregroundStyle(draft.day == session.today ? LedgerInk.muted : LedgerInk.amber)
                    TextField("0", text: $draft.kilograms)
                        .keyboardType(.decimalPad).focused($focused)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 62, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(LedgerInk.blue)
                        .accessibilityLabel("本次体重，公斤").accessibilityIdentifier("weight.kg")
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<41, id: \.self) { tick in
                            LedgerInk.blue.opacity(0.55).frame(width: 1, height: tick % 5 == 0 ? 14 : 8)
                                .frame(maxWidth: .infinity)
                        }
                    }.accessibilityHidden(true)
                    Text("单位为公斤 (kg)，最多两位小数").font(.footnote).foregroundStyle(LedgerInk.muted)
                }.padding(.vertical, 20)
            }.scrollDismissesKeyboard(.interactively)
            Picker("体重标签", selection: $draft.tag) {
                ForEach(WeightTag.allCases, id: \.self) { tag in Text(tag.title).tag(tag) }
            }.pickerStyle(.segmented).padding(.vertical, 10)
            if let error { Text(error).font(.subheadline).foregroundStyle(.red) }
            Button("保存体重") { save() }
                .buttonStyle(LedgerAction()).accessibilityIdentifier("weight.save")
                .padding(.vertical, 10)
        }
        .padding(.horizontal, 22).padding(.top, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .onAppear { focused = true }
        .disabled(saving).interactiveDismissDisabled(saving)
        .alert("覆盖已有\(draft.tag.title)？", isPresented: Binding(
            get: { conflict != nil }, set: { if !$0 { conflict = nil } }
        ), presenting: conflict) { original in
            Button("取消", role: .cancel) {}.accessibilityIdentifier("weight.keep")
            Button("确认覆盖", role: .destructive) { save(replacing: original) }
                .accessibilityIdentifier("weight.replace")
        } message: { original in
            let date = original.day.label(today: session.today)
            Text("\(date)已有\(original.tag.title) \(original.kilograms) kg，是否替换为 \(draft.kilograms) kg？")
        }
    }

    private func save(replacing original: WeightEntry? = nil) {
        guard !saving else { return }
        guard let grams = try? WeightEntry.parseGrams(draft.kilograms) else {
            error = "请输入大于 0 的体重，最多两位小数。"
            return
        }
        error = nil
        saving = true
        session.writes.enqueue {
            defer { saving = false }
            do {
                switch try await store.weights.save(day: draft.day, grams: grams, tag: draft.tag, replacing: original) {
                case .saved(let entry):
                    session.didWrite(on: entry.day)
                    dismiss()
                case .confirm(let previous):
                    conflict = previous
                }
            } catch WeightRepository.Failure.changed {
                error = "原记录已不存在，请核对日期和标签后重新保存。"
            } catch {
                self.error = "体重保存失败，请重试。"
            }
        }
    }
}
