import SwiftUI

struct TemplateListView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var templates: [FoodTemplate] = []
    @State private var editor: Editor?
    @State private var revision = 0
    @State private var readFailed = false
    let repository: TemplateRepository
    let onChanged: () -> Void

    private struct Editor: Identifiable {
        let id = UUID()
        let template: FoodTemplate?
    }

    var body: some View {
        NavigationStack {
            List {
                if readFailed {
                    Button("读取失败，请重新加载。") { revision += 1 }
                } else if templates.isEmpty {
                    Text("还没有常用模板").foregroundStyle(LedgerInk.muted)
                } else {
                    ForEach(templates, id: \.id) { template in
                        Button { editor = Editor(template: template) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(template.spec.name).font(.headline)
                                    Text(details(template.spec)).font(.subheadline).foregroundStyle(LedgerInk.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote)
                            }
                            .foregroundStyle(LedgerInk.navy)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("template.edit")
                        .accessibilityHint("编辑模板")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LedgerInk.paper)
            .navigationTitle("常用模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("template.done")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("新建") { editor = Editor(template: nil) }.accessibilityIdentifier("template.new")
                }
            }
            .task(id: revision) {
                do {
                    let items = try await repository.list()
                    guard !Task.isCancelled else { return }
                    templates = items
                    readFailed = false
                } catch {
                    if !Task.isCancelled { readFailed = true }
                }
            }
            .sheet(item: $editor) { editor in
                TemplateForm(template: editor.template, repository: repository) {
                    revision += 1
                    onChanged()
                }
            }
        }
    }

    private func details(_ spec: FoodSpec) -> String {
        [spec.portion, spec.kcal.map { "\($0) kcal" } ?? "热量未填", spec.category.map { "分类：\($0.title)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

private struct TemplateForm: View {
    @Environment(LedgerSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var portion: String
    @State private var kcal: String
    @State private var category: FoodCategory?
    @State private var confirmingDelete = false
    @State private var submitting = false
    @State private var errorText: String?
    private let id: UUID?
    private let repository: TemplateRepository
    private let onChanged: () -> Void

    init(template: FoodTemplate?, repository: TemplateRepository, onChanged: @escaping () -> Void) {
        id = template?.id
        self.repository = repository
        self.onChanged = onChanged
        _name = State(initialValue: template?.spec.name ?? "")
        _portion = State(initialValue: template?.spec.portion ?? "")
        _kcal = State(initialValue: template?.spec.kcal.map(String.init) ?? "")
        _category = State(initialValue: template?.spec.category)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称（必填）", text: $name).accessibilityIdentifier("template.name")
                    TextField("份量", text: $portion).accessibilityIdentifier("template.portion")
                    TextField("默认热量 (kcal)", text: $kcal)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("template.kcal")
                    Picker("分类", selection: $category) {
                        Text("未分类").tag(FoodCategory?.none)
                        ForEach(FoodCategory.allCases, id: \.self) { option in
                            Text(option.title).tag(Optional(option))
                        }
                    }
                    .accessibilityIdentifier("template.category")
                }
                if let id {
                    Button("删除模板", role: .destructive) { confirmingDelete = true }
                        .accessibilityIdentifier("template.delete")
                        .alert("删除这个模板？", isPresented: $confirmingDelete) {
                            Button("取消", role: .cancel) {}
                            Button("删除", role: .destructive) {
                                submit { try await repository.delete(id) }
                            }
                            .accessibilityIdentifier("template.confirm")
                        } message: {
                            Text("已保存的饮食记录不受影响。")
                        }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LedgerInk.paper)
            .safeAreaInset(edge: .bottom) {
                if let errorText {
                    Text(errorText).font(.subheadline).foregroundStyle(.red).padding()
                }
            }
            .navigationTitle(id == nil ? "新建模板" : "编辑模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        submit {
                            let spec = try FoodSpec(name: name, portion: portion,
                                                    kcal: FoodDraft.parseKcal(kcal), category: category)
                            _ = try await repository.save(spec, id: id)
                        }
                    }
                    .accessibilityIdentifier("template.save")
                }
            }
        }
        .disabled(submitting)
        .interactiveDismissDisabled(submitting)
    }

    private func submit(_ write: @escaping @MainActor () async throws -> Void) {
        guard !submitting else { return }
        submitting = true
        errorText = nil
        session.writes.enqueue {
            do {
                try await write()
                onChanged()
                dismiss()
                return
            } catch TemplateRepository.Failure.duplicate {
                errorText = "该食物已在常用模板中"
            } catch FoodDraft.Invalid.empty {
                errorText = "请输入模板名称。"
            } catch FoodDraft.Invalid.energy {
                errorText = "热量请填写有效的非负整数，或留空。"
            } catch {
                errorText = "写入失败，输入已保留，请重试。"
            }
            submitting = false
        }
    }
}
