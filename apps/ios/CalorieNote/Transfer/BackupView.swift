import SwiftUI
import UniformTypeIdentifiers

extension BackupSummary {
    var comparisonRange: String {
        rangeText.replacingOccurrences(of: " — ", with: "\n至 ")
    }

    var rangeText: String {
        guard let range else { return "暂无记录" }
        return range.lowerBound == range.upperBound ? range.lowerBound : "\(range.lowerBound) — \(range.upperBound)"
    }
}

struct BackupView: View {
    @State private var model: BackupModel
    @State private var document: JSONDocument?
    @State private var presenting = false

    init(store: LedgerStore) {
        _model = State(initialValue: BackupModel(writes: store.session.writes) {
            try await BackupCodec.snapshot(store.days.queue)
        })
    }

    var body: some View {
        TransferPage(title: "导出") {
            if let summary = model.summary {
                Label("记录日期范围", systemImage: "archivebox").foregroundStyle(LedgerInk.muted)
                Text(summary.rangeText).font(.headline.monospacedDigit())
                BackupInventory(summary: summary)
                Text("保留历史规则，不含已删除记录和删除标记。")
                    .font(.footnote).foregroundStyle(LedgerInk.muted)
            } else if model.busy { ProgressView() }
        }
        .safeAreaInset(edge: .bottom) { actions }
        .task { await model.load() }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.message {
                Text(message).accessibilityIdentifier("backup.message")
            }
            Label("明文 JSON，请妥善保管", systemImage: "lock.open").font(.headline).foregroundStyle(LedgerInk.amber)
            Text("文件未加密，能打开文件的人都能看到其中的记录。建议另存一份到这台设备以外。")
                .foregroundStyle(LedgerInk.muted)
            Button {
                Task {
                    guard model.summary != nil else { await model.load(); return }
                    guard let file = await model.beginExport() else { return }
                    document = JSONDocument(data: file.data, filename: file.filename)
                    presenting = true
                }
            } label: {
                Label(model.summary == nil ? "重新加载" : "导出完整备份", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(LedgerAction()).disabled(!model.canExport).accessibilityIdentifier("backup.save")
            .fileExporter(isPresented: $presenting, document: document, contentTypes: [.json],
                          defaultFilename: document?.filename) { result in
                document = nil
                switch result {
                case .success: model.finish(.saved)
                case .failure(let error) where (error as? CocoaError)?.code == .userCancelled: model.finish(.cancelled)
                case .failure: model.finish(.failed)
                }
            } onCancellation: {
                document = nil
                model.finish(.cancelled)
            }
        }.font(.footnote).padding(.horizontal, 22).padding(.vertical, 12).background(LedgerInk.paper)
    }
}

private struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    let filename: String

    init(data: Data, filename: String) {
        self.data = data
        self.filename = filename
    }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupInventory: View {
    let summary: BackupSummary
    var target: BackupSummary?
    var source = "所选备份"

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 11) {
            LedgerInk.navy.frame(height: 1)
            row(target == nil ? "备份内容" : "数据类型", target == nil ? "数量" : "当前数据", source)
                .foregroundStyle(LedgerInk.muted)
            if let target {
                row("记录范围", summary.comparisonRange, target.comparisonRange).font(.caption.monospacedDigit())
            }
            amount("饮食记录", \.entries, "笔")
            amount("常用模板", \.templates, "个")
            amount("体重记录", \.weights, "笔")
            amount("每日详情", \.details, "天")
            amount("热量规则", \.rules, "条")
            row("个人偏好", "已包含", "已包含", separator: false)
            LedgerInk.navy.frame(height: 1)
        }.font(.subheadline.weight(.medium)).monospacedDigit()
    }

    private func amount(_ title: String, _ key: KeyPath<BackupSummary, Int>, _ unit: String) -> some View {
        let current = summary[keyPath: key]
        let other = target?[keyPath: key] ?? current
        let arrow = other == current ? "" : (other > current ? " ↑" : " ↓")
        return row(title, current.formatted() + (target == nil ? " \(unit)" : ""), other.formatted() + arrow)
    }

    @ViewBuilder private func row(_ label: String, _ value: String, _ other: String,
                                  separator: Bool = true) -> some View {
        GridRow {
            Text(label).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).multilineTextAlignment(.trailing)
            if target != nil {
                Text(other).multilineTextAlignment(.trailing).foregroundStyle(LedgerInk.blue)
            }
        }.padding(.vertical, 2)
        if separator { LedgerInk.line.frame(height: 1) }
    }
}
