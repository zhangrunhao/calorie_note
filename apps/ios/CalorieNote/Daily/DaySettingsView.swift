import SwiftUI

struct DayPanel: Identifiable {
    let id = UUID()
    let snapshot: DaySnapshot
    let scope: DaySettingsScope
}

struct DaySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerStore.self) private var store
    @Environment(LedgerSession.self) private var session
    @State private var draft: DaySettingsDraft
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focus: String?
    private let scope: DaySettingsScope
    private let weights: [WeightEntry]

    init(panel: DayPanel) {
        scope = panel.scope
        weights = panel.snapshot.weights
        _draft = State(initialValue: DaySettingsDraft(panel.snapshot))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LedgerFormHeader(title: scope == .defaults ? "热量目标" : "每日详情", cancelID: "settings.cancel",
                             hideKeyboard: focus == nil ? nil : { focus = nil })
            LedgerInk.navy.frame(height: 2)
            Text(draft.summary.day.label(today: session.today))
                .font(.subheadline.weight(.medium)).foregroundStyle(LedgerInk.muted).padding(.vertical, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch scope {
                    case .details:
                        details
                        singleTarget
                        inclusion
                        ForEach(weights, id: \.id) { entry in
                            if let tag = entry.tag {
                                LabeledContent(tag.title, value: "\(entry.kilograms) kg")
                            }
                        }
                    case .defaults:
                        defaults
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollDismissesKeyboard(.interactively)
            if let error { Text(error).font(.subheadline).foregroundStyle(.red).padding(.top, 6) }
            Button(scope == .defaults ? "保存目标" : "保存详情", action: save)
                .buttonStyle(LedgerAction()).padding(.vertical, 12)
                .accessibilityIdentifier("settings.save")
        }
        .padding(.horizontal, 22).padding(.top, 16)
        .foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
        .interactiveDismissDisabled(saving)
        .disabled(saving)
    }

    @ViewBuilder private var details: some View {
        field("当天备注", text: $draft.note, id: "detail.note", numeric: false)
        VStack(alignment: .leading, spacing: 6) {
            Text("昨晚睡眠质量").font(.subheadline.bold())
            let labels = DayDetail.sleepLabels
            Menu {
                Picker("昨晚睡眠质量", selection: $draft.sleep) {
                    Text(labels[0]).tag(Int?.none)
                    ForEach((1...5).reversed(), id: \.self) { index in
                        Text(labels[index]).tag(Optional(index))
                    }
                }
            } label: {
                HStack {
                    Text(labels[draft.sleep ?? 0])
                    Spacer()
                    Image(systemName: "chevron.down").font(.footnote)
                }.ledgerField()
            }.accessibilityIdentifier("detail.sleep")
        }
        field("运动记录", text: $draft.workout, id: "detail.workout", numeric: false)
    }

    private var singleTarget: some View {
        VStack(alignment: .leading, spacing: 6) {
            field("当天热量目标 (kcal)", text: $draft.target, id: "day.target", hint: "跟随默认")
            let fallback = draft.fallback(today: session.today)?.target
            caption(fallback.map { "留空跟随默认目标：\($0.formatted()) kcal" } ?? "留空跟随默认，所选日暂无默认目标。")
        }
    }

    private var inclusion: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("当天热量是否计入平均值").font(.subheadline.bold())
            Picker("热量是否计入平均值", selection: $draft.mode) {
                Text("自动").tag(StatsMode.auto)
                Text("计入").tag(StatsMode.include)
                Text("排除").tag(StatsMode.exclude)
            }.pickerStyle(.segmented)
            let included = CalorieEngine.includes(draft.mode, day: draft.summary.day, today: session.today,
                                                   total: draft.summary.known)
            caption(included ? "该日计入平均值。" : "该日不计入平均值，仍保留当天合计。")
        }
    }

    @ViewBuilder private var defaults: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("每日默认设置").font(.headline)
            caption("从今天（\(session.today.label(today: session.today))）起生效，过去的日期不受影响。")
        }
        VStack(alignment: .leading, spacing: 6) {
            field("默认每日目标 (kcal)", text: $draft.defaultTarget, id: "goal.default")
            caption("留空关闭默认目标，不影响单日目标。")
        }
        VStack(alignment: .leading, spacing: 6) {
            field("分级差值 (kcal)", text: $draft.delta, id: "goal.delta")
            caption("超出目标达到此值时，进入特殊场景。关闭默认目标时保留差值。")
        }
        if let bands = draft.preview(today: session.today) {
            VStack(alignment: .leading, spacing: 8) {
                Text("所选日分级预览 (kcal)").font(.subheadline.bold())
                HStack(alignment: .top, spacing: 6) {
                    band(.green, "≤ \(bands.target)", "green")
                    let middle = bands.delta == 1 ? "—" : "\(Decimal(bands.target) + 1)–\(bands.redStart - 1)"
                    band(.yellow, middle, "yellow")
                    band(.red, "≥ \(bands.redStart)", "red")
                }
            }
        }
    }

    private func band(_ level: Level, _ range: String, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(level.title).foregroundStyle(level.ink)
            Text(range).monospacedDigit().accessibilityIdentifier("goal.\(id)")
        }.font(.footnote.bold()).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(LedgerInk.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func field(_ title: String, text: Binding<String>, id: String, hint: String = "",
                       numeric: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold())
            TextField(hint, text: text, axis: numeric ? .horizontal : .vertical)
                .lineLimit(numeric ? 1...1 : 2...5)
                .keyboardType(numeric ? .numberPad : .default)
                .focused($focus, equals: id)
                .ledgerField()
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        error = nil
        let today = session.today
        session.writes.enqueue {
            defer { saving = false }
            do {
                try await store.days.apply(draft.changes(for: scope), on: draft.summary.day, today: today)
                session.didWrite(on: nil)
                dismiss()
            } catch let issue as DaySettingsDraft.Invalid {
                error = issue.errorDescription
            } catch {
                self.error = "保存失败，请重试。"
            }
        }
    }
}
