import SwiftUI
import UniformTypeIdentifiers

struct RestoreView: View {
    private let service: RestoreService
    @State private var model: RestoreModel
    @State private var choosing = false
    @State private var safety: LedgerBackup?

    init(store: LedgerStore) {
        service = store.restore
        _model = State(initialValue: RestoreModel(writes: store.session.writes, prepare: store.restore.prepare,
                                                  replace: store.restore.replace))
    }

    var body: some View {
        TransferPage(title: "导入") {
            Label("选择恢复来源", systemImage: "checkmark.shield").font(.title2.bold())
            Text("预览并确认后，才会替换本机数据。")
                .font(.subheadline).foregroundStyle(LedgerInk.muted)
            LedgerInk.navy.frame(height: 1)
            Button {
                model.cancel()
                #if CALORIE_TESTING
                if let fixture = ProcessInfo.processInfo.environment["CALORIE_RESTORE_FIXTURE"] {
                    selectFixture(fixture)
                    return
                }
                #endif
                choosing = true
            } label: {
                TransferRow(title: "从备份文件恢复", hint: "选择一份完整备份 JSON", icon: "folder")
            }.accessibilityIdentifier("restore.file")
            if let safety { rollback(safety) }
            LedgerInk.navy.frame(height: 1)
            if model.loading {
                HStack {
                    ProgressView("正在校验备份…")
                    Spacer()
                    Button("取消", action: model.cancel)
                }
            } else if let failure = model.failure {
                Text(failure.message).font(.subheadline).foregroundStyle(.red)
                    .accessibilityIdentifier("restore.failure")
            }
            Label("恢复前会先保存安全副本", systemImage: "clock.arrow.circlepath").font(.headline)
            Text("仅保留最近一份，不限时间。下次恢复成功后才会替换。安全副本留在本机，不能代替设备外的备份。")
                .font(.subheadline).foregroundStyle(LedgerInk.muted)
        }
        .task(id: model.failure) { safety = await service.available() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await model.select(.file(url)) }
            case .failure(let error) where (error as? CocoaError)?.code == .userCancelled: model.cancel()
            case .failure: model.selectionFailed()
            }
        } onCancellation: { model.cancel() }
        .navigationDestination(isPresented: Binding(
            get: { model.preview != nil },
            set: { if !$0 && model.preview != nil { model.cancel() } }
        )) {
            if let preview = model.preview { RestorePreviewView(model: model, preview: preview) }
        }
        .onDisappear { if model.loading { model.cancel() } }
    }

    #if CALORIE_TESTING
    private func selectFixture(_ name: String) {
        let json: String
        switch name {
        case "future":
            json = #"{"type":"calorie-note.backup","version":4,"new":{"value":1.5}}"#
        case "onlyNight":
            json = """
            {"type":"calorie-note.backup","version":2,"createdAt":1,"entries":[],"templates":[],
             "weights":[{"id":"C0000000-0000-4000-8000-000000000002","recordDate":"2026-12-07",
                         "weightG":62230,"tagCode":"night","createdAt":5,"updatedAt":5}],
             "details":[],"rules":[],"preferences":{"id":1,"defaultWeightTag":"night",
             "statsWeightTag":"morning","createdAt":1,"updatedAt":22}}
            """
        default: model.selectionFailed(); return
        }
        let url = service.copies.ledger.deletingLastPathComponent().appending(path: "fixture.json")
        do {
            try Data(json.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            Task { await model.select(.file(url)) }
        } catch { model.selectionFailed() }
    }
    #endif

    @ViewBuilder private func rollback(_ copy: LedgerBackup) -> some View {
        let summary = copy.summary
        LedgerInk.line.frame(height: 1)
        Text("上次恢复前的安全副本").font(.footnote.bold()).foregroundStyle(LedgerInk.muted)
        Button {
            Task { await model.select(.safety) }
        } label: {
            TransferRow(title: "回退到上次恢复前", hint: copy.timeLabel, icon: "clock.arrow.circlepath")
        }.accessibilityIdentifier("restore.rollback")
        LedgerInk.line.frame(height: 1)
        LabeledContent("记录范围", value: summary.rangeText).font(.subheadline)
        LabeledContent("饮食记录", value: "\(summary.entries) 笔").font(.subheadline)
    }
}

private struct RestorePreviewView: View {
    let model: RestoreModel
    let preview: RestorePreview
    @State private var confirming = false

    private var rollback: Bool { preview.rollback }
    private var action: String { rollback ? "回退到上次恢复前" : "恢复数据" }
    private var explanation: String {
        let message = "将先保存当前账本的安全副本，再整体覆盖本机数据，不合并。"
        return preview.reference == nil ? message : message + "成功后，本次副本会替换旧副本。"
    }

    var body: some View {
        TransferPage(title: rollback ? "回退预览" : "恢复预览") {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(rollback ? "安全副本时间" : "备份时间").font(.footnote).foregroundStyle(LedgerInk.muted)
                    Text(preview.target.timeLabel).font(.headline.monospacedDigit())
                }
                Spacer()
                Label("校验通过", systemImage: "checkmark.circle").font(.footnote.bold()).foregroundStyle(.green)
            }
            if preview.sourceVersion != .version3 {
                Text("旧版账本中的晚重不会导入，原有的热量统计选择将全部重置为未排除。下方显示处理后的记录。")
                    .font(.subheadline).foregroundStyle(LedgerInk.amber)
                    .accessibilityIdentifier("restore.legacy")
            }
            BackupInventory(summary: preview.current.summary, target: preview.target.summary,
                            source: rollback ? "安全副本" : "所选备份")
            Text("数量相同不代表内容相同。").font(.footnote).foregroundStyle(LedgerInk.muted)
        }
        .safeAreaInset(edge: .bottom) { actions }
        .alert(rollback ? "确认回退？" : "确认恢复？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}.accessibilityIdentifier("restore.cancel")
            Button(rollback ? "确认回退" : "确认恢复", role: .destructive) {
                Task { await model.confirm(preview.id) }
            }.accessibilityIdentifier("restore.confirm")
        } message: { Text(explanation) }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("整体覆盖，不合并", systemImage: "exclamationmark.triangle").font(.headline)
                .foregroundStyle(LedgerInk.amber)
            if preview.target.summary.isEmpty {
                Text("这是空账本，继续将覆盖本机现有记录。")
                    .font(.subheadline.bold()).foregroundStyle(.red).accessibilityIdentifier("restore.empty")
            }
            Text("先保存当前账本的安全副本，再替换数据。")
                .font(.footnote).foregroundStyle(LedgerInk.muted)
            Button { confirming = true } label: {
                if model.committing {
                    ProgressView("正在恢复…")
                } else {
                    Label(action, systemImage: "clock.arrow.circlepath")
                }
            }
            .buttonStyle(LedgerAction()).disabled(model.committing).accessibilityIdentifier("restore.apply")
        }.padding(.horizontal, 22).padding(.vertical, 12).background(LedgerInk.paper)
    }
}

private extension LedgerBackup {
    var timeLabel: String {
        let instant = Date(timeIntervalSince1970: Double(createdAt) / 1_000)
        return instant.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().second())
    }
}

private extension RestoreFailure {
    var message: String {
        switch self {
        case .selection: "无法读取文件，请检查文件位置和访问权限后重新选择。"
        case .newerVersion: "此备份由更高版本的 App 创建，请更新 App 后重试。"
        case .invalid: "校验未通过，请选择兼容的完整备份 JSON。"
        case .unavailable: "安全副本不可用，请选择其他完整备份。"
        case .read: "无法读取当前账本，请稍后重新核对。"
        case .changed: "账本或安全副本已变化，请重新选择并核对。"
        case .protection: "创建安全副本失败，原账本未变。请检查可用空间后重新选择。"
        case .replacement: "替换失败，已核实原账本未变。请重新选择并核对。"
        case .uncertain: "无法确认恢复结果，已暂停写入。请重新打开应用核对。"
        case .busy: "已有恢复操作正在进行。"
        }
    }
}
