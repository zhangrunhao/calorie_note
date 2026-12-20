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
            Text("记录饮食")
                .font(.custom("STSongti-SC-Bold", size: 31, relativeTo: .title))
                .padding(.top, 14)
            DayBar(selection: Binding(get: { session.selectedDay }, set: session.select), today: session.today)
                .padding(.vertical, 5)
            Rectangle().frame(height: 2)
            searchField
            ScrollView {
                LazyVStack(spacing: 0) {
                    newRecord
                    sectionTitle("常用模板", detail: "点名称调整，点 ＋ 添加", manage: true)
                    if let error = model.readError {
                        Text(error).padding(.top)
                        Button("重新加载", action: model.invalidate).buttonStyle(.bordered)
                    } else {
                        library
                    }
                }
            }
            .id(model.query)
            .scrollDismissesKeyboard(.interactively)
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
            LedgerInk.navy.frame(height: 1.5)
            HStack {
                if let summary = session.snapshot?.summary {
                    CalorieSummaryView(summary: summary, compact: true)
                } else {
                    LedgerLoadStatus()
                }
                Spacer(minLength: 4)
                Button("完成", action: session.finishEntry)
                    .buttonStyle(LedgerAction())
                    .frame(width: 110)
                    .disabled(model.isSaving)
                    .accessibilityIdentifier("entry.done")
            }
            .padding(.vertical, 12)
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: model.revision) { await model.reload() }
        .sheet(isPresented: $managing) {
            TemplateListView(repository: model.templates, onChanged: model.invalidate)
        }
        .sheet(item: $form, onDismiss: { searching = restoreSearch }, content: { form in
            FoodForm(draft: form.draft, editingID: nil, adjusting: form.adjusting, onCommitted: session.didWrite)
                .environment(form.submission)
        })
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(LedgerInk.muted)
            TextField("搜名称、份量或输入热量", text: Binding(get: { model.query }, set: model.setQuery))
                .focused($searching)
                .submitLabel(.done)
                .onSubmit { searching = false }
                .accessibilityIdentifier("entry.search")
            if !model.query.isEmpty {
                Button { model.setQuery("") } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(LedgerInk.muted)
                }
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(LedgerInk.muted.opacity(0.6)))
        .padding(.top, 16)
    }

    @ViewBuilder private var newRecord: some View {
        Button {
            present(.new(named: model.query, on: session.selectedDay), adjusting: false)
        } label: {
            HStack {
                Label("新建饮食记录", systemImage: "plus")
                Spacer()
                Image(systemName: "chevron.right").font(.footnote)
            }
            .font(.headline).foregroundStyle(LedgerInk.blue)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .disabled(model.isSaving)
        .accessibilityIdentifier("food.new")
        if let draft = FoodDraft.quick(model.query, on: session.selectedDay) {
            Button { model.enqueue(draft) } label: {
                Text("快速记录 \(draft.kcalText) kcal")
                    .font(.headline).foregroundStyle(LedgerInk.blue)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("entry.quick")
        }
    }

    @ViewBuilder private var library: some View {
        ForEach(model.results.templates, id: \.id) { template in
            row(template.spec, template: true)
        }
        sectionTitle("历史记录", detail: "\(model.results.history.count) 项")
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

    private func sectionTitle(_ title: String, detail: String, manage: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(detail).font(.footnote).foregroundStyle(LedgerInk.muted)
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
                        if let category = spec.category {
                            Text("分类：\(category.title)").font(.footnote).foregroundStyle(LedgerInk.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Text(spec.portion ?? "—").font(.subheadline).foregroundStyle(LedgerInk.muted)
                        .frame(width: 66, alignment: .trailing)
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
                    .frame(width: 32, height: 32)
                    .background(LedgerInk.blue.opacity(template ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(LedgerInk.blue.opacity(0.45)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("添加\(spec.name)")
            .accessibilityValue([spec.portion, spec.kcal.map { "\($0) kcal" } ?? "热量未填", spec.category?.title]
                .compactMap { $0 }.joined(separator: "，"))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { LedgerInk.line.frame(height: 1) }
    }

    private func present(_ draft: FoodDraft, adjusting: Bool) {
        restoreSearch = searching
        searching = false
        form = EntryForm(draft: draft, adjusting: adjusting, submission: model.formSubmission())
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
