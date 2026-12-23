import SwiftUI

struct FoodEntryView: View {
    @Environment(LedgerSession.self) private var session
    @State var model: FoodEntryModel
    @State private var form: EntryForm?
    @State private var restoreSearch = false
    @State private var managing = false
    @State private var promotionError: String?
    @FocusState private var searching: Bool

    private struct EntryForm: Identifiable {
        let id = UUID()
        let draft: FoodDraft
        let submission: FoodSubmission
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LedgerFormHeader(title: "记饮食", cancelID: "entry.close",
                             hideKeyboard: searching ? { searching = false } : nil)
            .lineLimit(1).minimumScaleFactor(0.65)
            .disabled(model.isSaving)
            .padding(.top, 18)
            searchField
            ScrollView {
                LazyVStack(spacing: 0) {
                    newRecord
                    sectionTitle("常用", count: model.results.templates.count, manage: true)
                    if let error = model.readError {
                        Text(error).padding(.top)
                        Button("重新加载", action: model.invalidate).buttonStyle(.bordered)
                    } else {
                        library
                    }
                }
            }
            .id(model.inputVersion)
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(DragGesture().onChanged(dismissSearchOnDrag))
            .accessibilityIdentifier("entry.results")
            .overlay(alignment: .bottom) { notice }
            if let error = promotionError {
                HStack {
                    Text(error).font(.subheadline).foregroundStyle(.red)
                    Button("关闭") { promotionError = nil }
                }
            }
            if let error = model.writeError {
                HStack {
                    Text(error).font(.subheadline).foregroundStyle(.red)
                    Button("关闭", action: model.dismissWriteError)
                }
            }
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .interactiveDismissDisabled(model.isSaving)
        .task(id: model.revision) { await model.reload() }
        .sheet(isPresented: $managing) {
            TemplateListView(repository: model.templates, onChanged: model.invalidate)
        }
        .sheet(item: $form, onDismiss: {
            if restoreSearch { searching = true }
            restoreSearch = false
        }, content: { form in
            FoodForm(draft: form.draft, editingID: nil, onCommitted: session.didWrite)
                .environment(form.submission)
                .presentationDragIndicator(.visible)
        })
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
            Text(name.isEmpty ? "新建饮食" : "新建「\(name)」")
                .font(.body.bold()).lineLimit(2).padding(.leading, 6)
            Spacer(minLength: 0)
            Button {
                restoreSearch = searching
                searching = false
                let draft = FoodDraft.new(named: name, on: session.selectedDay)
                form = EntryForm(draft: draft, submission: model.formSubmission())
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isSaving)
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
        sectionTitle("历史记录", count: model.results.history.count)
        ForEach(model.results.history, id: \.historyID) { spec in
            row(spec, template: false)
                .contextMenu {
                    Button("加入常用") { promote(spec) }
                }
        }
    }

    private func promote(_ spec: FoodSpec) {
        promotionError = nil
        session.writes.enqueue {
            do {
                _ = try await model.templates.save(spec, id: nil)
                model.invalidate()
            } catch TemplateRepository.Failure.duplicate {
                promotionError = "该食物已在常用模板中"
            } catch {
                promotionError = "加入常用失败，请重试。"
            }
        }
    }

    private func sectionTitle(_ title: String, count: Int, manage: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: manage ? "star.fill" : "clock")
                .font(.footnote.bold()).foregroundStyle(LedgerInk.blue).accessibilityHidden(true)
            if count == 0 && model.readError == nil {
                let section = manage ? "常用食物" : title
                Text(FoodDraft.nonBlank(model.query) == nil ? "暂无\(section)" : "没有匹配的\(section)")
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
        HStack(spacing: 6) {
            ReuseLabel(spec: spec, subtitle: model.results.subtitle(for: spec))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier(template ? "template.row" : "history.row")
            Button { model.enqueue(spec.draft(on: session.selectedDay)) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(LedgerInk.blue)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("添加\(spec.name)")
            .accessibilityValue([spec.kcal.map { "\($0) kcal" } ?? "热量未填", spec.category?.title]
                .compactMap { $0 }.joined(separator: "，"))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { LedgerInk.line.frame(height: 1) }
    }

    @ViewBuilder private var notice: some View {
        if let notice = model.notice {
            Text(notice.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(LedgerInk.navy, in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 8)
                .allowsHitTesting(false)
                .accessibilityIdentifier("entry.notice")
                .task(id: notice.id) {
                    try? await Task.sleep(for: .seconds(2))
                    model.dismissNotice(id: notice.id)
                }
        }
    }
}

private struct ReuseLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let spec: FoodSpec
    let subtitle: String?

    var body: some View {
        let energy = spec.kcal?.formatted()
        let stacked = typeSize.isAccessibilitySize || (energy?.count ?? 0) > 7
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                             : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(spec.name).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(LedgerInk.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let energy {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(energy).font(.body.bold()).monospacedDigit()
                    Text("kcal").font(.caption).foregroundStyle(LedgerInk.muted)
                }
                .layoutPriority(1)
            } else {
                Text("未填").font(.footnote.bold()).foregroundStyle(LedgerInk.amber)
                    .accessibilityLabel("热量未填").layoutPriority(1)
            }
        }
        .padding(.vertical, 5).padding(.leading, 6)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}
