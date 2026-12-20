import SwiftUI
import UniformTypeIdentifiers

/// Period details only request raw data when a preview or export is requested.
struct PeriodReviewActions: View {
    @State private var model: ReviewModel

    init(store: LedgerStore, range: ClosedRange<Day>) {
        _model = State(initialValue: ReviewModel(statistics: store.statistics, range: range,
                                                 make: ReviewExport(days: store.days).make))
    }

    var body: some View {
        ReviewExportView(model: model)
            .task(id: model.refreshKey) {
                if model.needsReview { await model.prepare() }
            }
    }
}

struct ReviewExportView: View {
    let model: ReviewModel
    @State private var showingPreview = false

    var body: some View {
        VStack(spacing: 10) {
            ReviewStatus(model: model)
            HStack(spacing: 10) {
                Button {
                    Task {
                        await model.prepare()
                        showingPreview = model.confirmPreview()
                    }
                } label: {
                    Label("预览", systemImage: "eye").font(.headline).foregroundStyle(LedgerInk.blue)
                        .frame(minWidth: 94, minHeight: 52)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LedgerInk.blue))
                }
                .disabled(model.busy || model.invalidRange)
                .accessibilityIdentifier("review.preview")
                SaveReviewButton(model: model, identifier: "review.save")
            }
        }.padding(.vertical, 12)
        .sheet(isPresented: $showingPreview) { ReviewPreview(model: model) }
    }
}

private struct ReviewStatus: View {
    let model: ReviewModel

    var body: some View {
        VStack(spacing: 5) {
            if model.loadFailed {
                Button("生成失败，重新加载") { Task { await model.prepare() } }
                    .foregroundStyle(LedgerInk.blue)
            } else if model.needsReview {
                Text("内容已变化，请重新核对预览。").foregroundStyle(LedgerInk.amber)
            } else if let message = model.message {
                Text(message).accessibilityIdentifier("review.message")
            }
            Text("复盘文件为明文 JSON，不能用于恢复。").foregroundStyle(LedgerInk.muted)
        }.font(.footnote)
    }
}

private struct ReviewPreview: View {
    @Environment(\.dismiss) private var dismiss
    let model: ReviewModel

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("复盘预览").font(.custom("STSongti-SC-Bold", size: 26, relativeTo: .title2))
                Spacer()
                Button("关闭") { dismiss() }.foregroundStyle(LedgerInk.blue).frame(minHeight: 44)
                    .accessibilityIdentifier("review.close")
            }
            LedgerInk.navy.frame(height: 1)
            if let file = model.file {
                Text(file.filename).font(.footnote.monospaced()).foregroundStyle(LedgerInk.blue)
                    .accessibilityIdentifier("review.filename")
                ReviewText(data: file.data)
            } else {
                Spacer()
                if model.busy { ProgressView() }
                Spacer()
            }
            ReviewStatus(model: model)
            if model.needsReview {
                Button("已重新核对") { _ = model.confirmPreview() }
                    .buttonStyle(LedgerAction()).disabled(model.file == nil)
            } else {
                SaveReviewButton(model: model, identifier: "review.preview.save")
            }
        }
        .padding(20).foregroundStyle(LedgerInk.navy)
        .presentationBackground(LedgerInk.paper)
    }
}

private struct ReviewText: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.adjustsFontForContentSizeCategory = true
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let text = String(data: data, encoding: .utf8)
        if view.text != text { view.text = text }
    }
}

private struct SaveReviewButton: View {
    let model: ReviewModel
    let identifier: String
    @State private var document: JSONDocument?
    @State private var presenting = false

    var body: some View {
        Button {
            Task {
                await model.prepare()
                guard let file = model.beginExport() else { return }
                document = JSONDocument(data: file.data, filename: file.filename)
                presenting = true
            }
        } label: {
            Label("导出复盘 JSON", systemImage: "square.and.arrow.down").lineLimit(1).minimumScaleFactor(0.75)
        }
        .buttonStyle(LedgerAction())
        .accessibilityIdentifier(identifier)
        .disabled(model.busy || model.invalidRange || model.needsReview)
        .fileExporter(isPresented: $presenting, document: document, contentTypes: [.json],
                      defaultFilename: document?.filename) { result in
            document = nil
            switch result {
            case .success: model.finish(.saved)
            case .failure(let error) where (error as? CocoaError)?.code == .userCancelled:
                model.finish(.cancelled)
            case .failure: model.finish(.failed)
            }
        } onCancellation: {
            document = nil
            model.finish(.cancelled)
        }
    }
}

struct JSONDocument: FileDocument {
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
