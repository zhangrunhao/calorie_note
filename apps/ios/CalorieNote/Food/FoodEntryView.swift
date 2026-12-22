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
        let adjusting: Bool
        let submission: FoodSubmission
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LedgerFormHeader(title: "记饮食", cancelID: "entry.close",
                             hideKeyboard: searching ? { searching = false } : nil)
                .disabled(model.isSaving)
                .padding(.top, 18)
            searchField
            newRecord
            ScrollView {
                LazyVStack(spacing: 0) {
                    sectionTitle("常用", manage: true)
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
            FoodForm(draft: form.draft, editingID: nil, adjusting: form.adjusting, onCommitted: session.didWrite)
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
                .focused($searching)
                .submitLabel(.done)
                .onSubmit { searching = false }
                .accessibilityIdentifier("entry.search")
            if !model.query.isEmpty {
                Button {
                    model.setQuery("")
                    searching = true
                } label: {
                    Text("清空").font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("清空搜索")
                .accessibilityIdentifier("entry.clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(.white.opacity(searching ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(searching ? LedgerInk.blue : LedgerInk.muted.opacity(0.6), lineWidth: searching ? 2 : 1)
        }
        .padding(.top, 8)
    }

    private var newRecord: some View {
        let name = FoodDraft.nonBlank(model.query) ?? ""
        return Button {
            present(.new(named: name, on: session.selectedDay), adjusting: false)
        } label: {
            HStack {
                Label(name.isEmpty ? "新建饮食" : "新建「\(name)」", systemImage: "plus")
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote)
            }
            .font(.headline).foregroundStyle(LedgerInk.blue)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .disabled(model.isSaving)
        .accessibilityIdentifier("food.new")
    }

    @ViewBuilder private var library: some View {
        if model.results.templates.isEmpty { emptyLabel("常用食物") }
        ForEach(model.results.templates, id: \.id) { template in
            row(template.spec, template: true)
        }
        sectionTitle("历史记录", detail: "\(model.results.history.count) 项")
        if model.results.history.isEmpty { emptyLabel("历史记录") }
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

    private func emptyLabel(_ section: String) -> some View {
        Text(FoodDraft.nonBlank(model.query) == nil ? "暂无\(section)" : "没有匹配的\(section)")
            .font(.subheadline).foregroundStyle(LedgerInk.muted)
            .frame(maxWidth: .infinity, minHeight: 48)
    }

    private func sectionTitle(_ title: String, detail: String? = nil, manage: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            if let detail { Text(detail).font(.footnote).foregroundStyle(LedgerInk.muted) }
            if manage {
                Button("管理") { managing = true }
                    .font(.subheadline.bold()).foregroundStyle(LedgerInk.blue)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) { LedgerInk.navy.frame(height: 1) }
    }

    private func row(_ spec: FoodSpec, template: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                present(spec.draft(on: session.selectedDay), adjusting: true)
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spec.name).font(.body.weight(.semibold))
                        if let subtitle = model.results.subtitle(for: spec) {
                            Text(subtitle).font(.footnote).foregroundStyle(LedgerInk.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        if let kcal = spec.kcal {
                            Text(kcal.formatted()).font(.title3.weight(.semibold)).monospacedDigit()
                            Text("kcal").font(.caption)
                        } else {
                            Text("未填").font(.footnote.bold()).foregroundStyle(LedgerInk.amber)
                        }
                    }.frame(width: 76, alignment: .trailing)
                }
                .padding(.vertical, 6)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .disabled(model.isSaving)
            .accessibilityHint("调整本次记录")
            .accessibilityIdentifier(template ? "template.row" : "history.row")
            Button { model.enqueue(spec.draft(on: session.selectedDay)) } label: {
                Image(systemName: "plus")
                    .foregroundStyle(LedgerInk.blue)
                    .frame(width: 30, height: 30)
                    .background(LedgerInk.blue.opacity(template ? 0.08 : 0), in: Circle())
                    .overlay(Circle().stroke(LedgerInk.blue.opacity(template ? 0 : 0.35)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("添加\(spec.name)")
            .accessibilityValue([spec.kcal.map { "\($0) kcal" } ?? "热量未填", spec.category?.title]
                .compactMap { $0 }.joined(separator: "，"))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { LedgerInk.line.frame(height: 1) }
    }

    private func present(_ draft: FoodDraft, adjusting: Bool) {
        restoreSearch = searching
        searching = false
        form = EntryForm(draft: draft, adjusting: adjusting, submission: model.formSubmission(adjusting: adjusting))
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
