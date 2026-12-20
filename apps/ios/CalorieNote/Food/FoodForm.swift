import SwiftUI

struct FoodForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LedgerSession.self) private var session
    @Environment(FoodSubmission.self) private var submission
    @State private var draft: FoodDraft
    @State private var showsMore = false
    @State private var size: PresentationDetent = .fraction(0.58)
    @State private var confirmingDelete = false
    @FocusState private var focus: Field?
    private let editingID: UUID?
    private let adjusting: Bool
    private let onCommitted: (Day?) -> Void

    private enum Field { case name, kcal, note }

    init(draft: FoodDraft, editingID: UUID?, adjusting: Bool = false, onCommitted: @escaping (Day?) -> Void) {
        _draft = State(initialValue: draft)
        self.editingID = editingID
        self.adjusting = adjusting
        self.onCommitted = onCommitted
    }

    private var title: String {
        if adjusting { return "调整本次记录" }
        return editingID == nil ? "新建饮食" : "编辑饮食"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LedgerFormHeader(title: title, cancelID: "food.cancel", hideKeyboard: focus == nil ? nil : { focus = nil })
                .padding(.top, 18)
                .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    field("名称（必填）", text: $draft.name, id: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .kcal }
                    field("热量 (kcal，选填)", text: $draft.kcalText, id: .kcal)
                        .keyboardType(.numberPad)
                    if editingID != nil {
                        DayBar(selection: $draft.day, today: session.today, context: "draft")
                    }
                    LedgerInk.line.frame(height: 1)
                    Button {
                        if showsMore { focus = nil }
                        showsMore.toggle()
                        if showsMore { size = .large }
                    } label: {
                        HStack {
                            Text("更多信息").font(.subheadline.bold())
                            Spacer()
                            Image(systemName: showsMore ? "chevron.up" : "chevron.down").font(.caption.bold())
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("food.more")
                    .accessibilityValue(showsMore ? "已展开" : "已收起")
                    if showsMore {
                        VStack(alignment: .leading, spacing: 12) {
                            category
                            TextField("单笔备注", text: $draft.note, axis: .vertical)
                                .lineLimit(2...5)
                                .focused($focus, equals: .note)
                                .ledgerField()
                                .accessibilityLabel("单笔备注")
                                .accessibilityIdentifier("food.note")
                        }
                    }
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
                Button(editingID == nil ? "提交" : "保存修改") {
                    submit(.save(draft, id: editingID))
                }
                .buttonStyle(LedgerAction())
                .disabled(!draft.canSubmit)
                .accessibilityIdentifier("food.save")
            }.padding(.vertical, 12)
        }
        .padding(.horizontal, 22)
        .foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .presentationBackground(LedgerInk.paper)
        .presentationDetents([.fraction(0.58), .large], selection: $size)
        .interactiveDismissDisabled(submission.isSubmitting)
        .disabled(submission.isSubmitting)
        .onAppear {
            if editingID == nil && !adjusting { focus = draft.name.isEmpty ? .name : .kcal }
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
        session.writes.enqueue {
            await submission.submit(change) { day in
                onCommitted(day)
                dismiss()
            }
        }
    }
}
