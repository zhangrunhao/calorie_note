import SwiftUI

struct FoodForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @Environment(FoodSubmission.self) private var submission
    @State private var draft: FoodDraft
    @State private var showsNote: Bool
    @State private var confirmingDelete = false
    @FocusState private var focus: Field?
    private let editingID: UUID?
    private let adjusting: Bool
    private let onCommitted: (Day?) -> Void

    private enum Field { case name, kcal, portion, note }

    init(draft: FoodDraft, editingID: UUID?, adjusting: Bool = false, onCommitted: @escaping (Day?) -> Void) {
        _draft = State(initialValue: draft)
        _showsNote = State(initialValue: !draft.note.isEmpty)
        self.editingID = editingID
        self.adjusting = adjusting
        self.onCommitted = onCommitted
    }

    private var title: String {
        if adjusting { return "调整本次记录" }
        return editingID == nil ? "新建饮食记录" : "编辑饮食记录"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.custom("STSongti-SC-Bold", size: 26, relativeTo: .title2))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel("取消")
                .accessibilityIdentifier("food.cancel")
            }
            .padding(.top, 18)
            if draft.day != session.today {
                Text("记入 \(draft.day.label(today: session.today))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LedgerInk.amber)
                    .accessibilityIdentifier("draft.destination")
                    .padding(.bottom, 12)
            } else {
                Text("名称和热量至少填一项。")
                    .font(.subheadline).foregroundStyle(LedgerInk.muted).padding(.bottom, 12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    field("名称", text: $draft.name, id: .name)
                    HStack(alignment: .top, spacing: 12) {
                        field("本次热量 (kcal)", text: $draft.kcalText, id: .kcal)
                            .keyboardType(.numberPad)
                        field("份量", text: $draft.portion, id: .portion)
                    }
                    category
                    VStack(alignment: .leading, spacing: 0) {
                        Text("记录日期").font(.subheadline.bold())
                        DayBar(selection: $draft.day, today: session.today, context: "draft")
                    }
                    LedgerInk.line.frame(height: 1)
                    DisclosureGroup("备注", isExpanded: $showsNote) {
                        TextField("本笔备注", text: $draft.note, axis: .vertical)
                            .lineLimit(2...5)
                            .focused($focus, equals: .note)
                            .ledgerField()
                            .accessibilityIdentifier("food.note")
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(.vertical, 4)
            }
            .scrollDismissesKeyboard(.interactively)
            if let error = submission.writeError {
                Text(error).font(.subheadline).foregroundStyle(.red).padding(.top, 8)
            }
            HStack(spacing: 16) {
                if let editingID {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Image(systemName: "trash").foregroundStyle(.red).frame(width: 44, height: 52)
                    }
                    .accessibilityLabel("删除记录")
                    .accessibilityIdentifier("food.delete")
                    .alert("删除这笔饮食？", isPresented: $confirmingDelete) {
                        Button("取消", role: .cancel) {}.accessibilityIdentifier("delete.cancel")
                        Button("删除", role: .destructive) { submit(.delete(editingID)) }
                            .accessibilityIdentifier("delete.confirm")
                    } message: {
                        Text("删除后无法恢复，其他记录不受影响。")
                    }
                }
                Button(editingID == nil ? "保存记录" : "保存修改") {
                    submit(.save(draft, id: editingID))
                }
                .buttonStyle(LedgerAction())
                .accessibilityIdentifier("food.save")
            }.padding(.vertical, 12)
        }
        .padding(.horizontal, 22)
        .foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .presentationBackground(LedgerInk.paper)
        .interactiveDismissDisabled(submission.isSubmitting)
        .disabled(submission.isSubmitting)
        .onAppear {
            if editingID == nil && !adjusting { focus = draft.name.isEmpty ? .name : .kcal }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("收起键盘") { focus = nil }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, id: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold())
            TextField("", text: text)
                .focused($focus, equals: id)
                .ledgerField()
                .accessibilityLabel(title)
                .accessibilityIdentifier("food.\(id)")
        }
    }

    private var category: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("分类").font(.subheadline.bold())
            Menu {
                Picker("分类", selection: $draft.category) {
                    Text("未分类").tag(FoodCategory?.none)
                    ForEach(FoodCategory.allCases, id: \.self) { option in
                        Text(option.title).tag(Optional(option))
                    }
                }
            } label: {
                HStack {
                    Text(draft.category?.title ?? "未分类")
                    Spacer()
                    Image(systemName: "chevron.down").font(.footnote)
                }.ledgerField()
            }
            .accessibilityIdentifier("food.category")
        }
    }

    private func submit(_ change: FoodChange) {
        Task {
            await submission.submit(change) { day in
                onCommitted(day)
                dismiss()
            }
        }
    }
}

private extension View {
    func ledgerField() -> some View {
        self.padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(LedgerInk.muted.opacity(0.6)))
    }
}
