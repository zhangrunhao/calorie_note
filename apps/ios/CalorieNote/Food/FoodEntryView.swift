import SwiftUI

struct FoodEntryView: View {
    let model: FoodEntryModel
    @State private var managing = false
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField
            ScrollView {
                LazyVStack(spacing: 0) {
                    newRecord
                    if model.showsTemplates {
                        sectionTitle("常用", count: model.results.templates.count, manage: true)
                    }
                    if let error = model.readError {
                        Text(error).padding(.top)
                        Button("重新加载", action: model.invalidate).buttonStyle(.bordered)
                    } else {
                        library
                    }
                }
            }
            .disabled(model.isSaving)
            .id(model.inputVersion)
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(DragGesture().onChanged(dismissSearchOnDrag))
            .accessibilityIdentifier("entry.results")
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .navigationTitle("记饮食")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.isSaving)
        .toolbar {
            EntryToolbar(flow: model.flow, focused: searching) { searching = false }
        }
        .task(id: model.revision) { await model.reload() }
        .sheet(isPresented: $managing) {
            TemplateListView(repository: model.templates, onChanged: model.invalidate)
        }
        .onAppear {
            if model.flow.form == nil { searching = model.flow.restoreFocus }
        }
        .onChange(of: model.flow.form?.id) { _, id in
            if id == nil { searching = model.flow.restoreFocus }
        }
    }

    private func dismissSearchOnDrag(_ value: DragGesture.Value) {
        // A short list or a scroll boundary can receive a drag without changing its offset.
        if searching && abs(value.translation.height) > abs(value.translation.width) {
            searching = false
        }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(LedgerInk.muted)
            TextField("搜索食物名称", text: Binding(get: { model.query }, set: model.setQuery))
                .accessibilityLabel("搜索食物名称")
                .focused($searching)
                // Do not let navigation restore a cached first responder after an unfocused push.
                // Only replace the field, not its query or the results scroll view.
                .id(model.flow.form?.wasSearching == false)
                .submitLabel(.done)
                .onSubmit { searching = false }
                .accessibilityIdentifier("entry.search")
            if !model.query.isEmpty {
                Button {
                    model.setQuery("")
                    searching = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.gray)
                        .font(.system(size: 20))
                        .frame(minWidth: 46, minHeight: 46).contentShape(Rectangle())
                }
                .accessibilityLabel("清空搜索")
                .accessibilityIdentifier("entry.clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .background(.white.opacity(searching ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(searching ? LedgerInk.blue : LedgerInk.muted.opacity(0.6), lineWidth: searching ? 2 : 1)
        }
        .padding(.vertical, 8)
    }

    private var newRecord: some View {
        let name = FoodDraft.nonBlank(model.query) ?? ""
        return HStack {
            Button {
                model.open(.new, searching: searching)
            } label: {
                Text(name.isEmpty ? "新建饮食" : "新建「\(name)」")
                    .font(.body.bold()).lineLimit(2).padding(.leading, 6)
                    .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("food.newName")
            Spacer(minLength: 0)
            Button {
                model.open(.new, searching: searching)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("新建饮食")
            .accessibilityHint("有搜索词时会带入名称")
            .accessibilityIdentifier("food.new")
        }
        .foregroundStyle(LedgerInk.blue)
    }

    @ViewBuilder private var library: some View {
        ForEach(model.results.templates, id: \.id) { template in
            row(template.spec, template: true)
        }
        if !model.results.history.isEmpty {
            sectionTitle("历史记录", count: model.results.history.count)
        }
        ForEach(model.results.history, id: \.historyID) { spec in
            row(spec, template: false)
                .contextMenu {
                    Button("加入常用") { model.promote(spec) }
                }
        }
    }

    private func sectionTitle(_ title: String, count: Int, manage: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: manage ? "star.fill" : "clock")
                .font(.footnote.bold()).foregroundStyle(LedgerInk.blue).accessibilityHidden(true)
            if count == 0 && model.readError == nil {
                Text("暂无常用食物")
                    .font(.subheadline).foregroundStyle(LedgerInk.muted)
            } else {
                Text(title).font(.subheadline.bold()).accessibilityAddTraits(.isHeader)
                if model.readError == nil {
                    Text("\(count) 项").font(.footnote).foregroundStyle(LedgerInk.muted)
                }
            }
            Spacer(minLength: 0)
            if manage {
                Button { managing = true } label: {
                    Text("管理").font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
                        .frame(minWidth: 46, minHeight: 46).contentShape(Rectangle())
                }
            }
        }
        .padding(.leading, 10)
        .frame(minHeight: 36)
        .background(LedgerInk.blue.opacity(count == 0 ? 0 : 0.07), in: RoundedRectangle(cornerRadius: 7))
    }

    private func row(_ spec: FoodSpec, template: Bool) -> some View {
        let group: FoodEntryGroup = template ? .template : .history
        let loading = model.busy == .quick(group, spec.historyID) || model.busy == .promote(spec.historyID)
        return HStack(spacing: 6) {
            ReuseLabel(spec: spec, subtitle: model.results.subtitle(for: spec),
                       prefix: template ? "template" : "history") { focus in
                model.open(.prefill(group, spec), focus: focus, searching: searching)
            }
            Button { model.add(spec, from: group) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(LedgerInk.blue)
                    .frame(width: 48, height: 48)
                    .entryLoading(loading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier(template ? "template.add" : "history.add")
            .accessibilityLabel("添加\(spec.name)")
            .accessibilityValue(loading ? "保存中" : [spec.kcal.map { "\($0) kcal" } ?? "热量未填", spec.category?.title]
                .compactMap { $0 }.joined(separator: "，"))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { LedgerInk.line.frame(height: 1) }
    }
}

private struct ReuseLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let spec: FoodSpec
    let subtitle: String?
    let prefix: String
    let open: (FoodEntryForm.Focus) -> Void

    var body: some View {
        let energy = spec.kcal?.formatted()
        let stacked = typeSize.isAccessibilitySize || (energy?.count ?? 0) > 7
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                             : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { open(.name) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle).font(.footnote).foregroundStyle(LedgerInk.muted)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityIdentifier(prefix + ".name")
            Button { open(.kcal) } label: {
                Group {
                    if let energy {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(energy).font(.body.bold()).monospacedDigit()
                            Text("kcal").font(.caption).foregroundStyle(LedgerInk.muted)
                        }
                    } else {
                        Text("未填").font(.footnote.bold()).foregroundStyle(LedgerInk.amber)
                    }
                }
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier(prefix + ".kcal")
            .accessibilityLabel(energy.map { "\($0) kcal" } ?? "热量未填")
            .accessibilityHint("修改\(spec.name)本次热量")
            .layoutPriority(1)
        }
        .padding(.vertical, 2).padding(.leading, 6)
    }
}

struct EntryToolbar: ToolbarContent {
    let flow: FoodEntryFlow
    let focused: Bool
    let hideKeyboard: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if focused {
                Button("收起键盘", systemImage: "keyboard.chevron.compact.down", action: hideKeyboard)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: flow.toggleContinuous) {
                Text(flow.continuous ? "✓ 连续录入" : "连续录入")
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(flow.continuous ? Color.blue.opacity(0.16) : .clear, in: Capsule())
            }
            .accessibilityIdentifier("entry.continuous")
            .accessibilityAddTraits(flow.continuous ? .isSelected : [])
            .disabled(flow.busy != nil)
        }
    }
}
