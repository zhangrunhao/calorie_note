import SwiftUI

struct DataView: View {
    let store: LedgerStore
    @State private var summary: BackupSummary?
    @State private var failed = false

    var body: some View {
        TransferPage(title: "数据管理", back: "首页") {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text("本机饮食记录").font(.headline)
                    if let summary {
                        Text("\(summary.entries) 笔").font(.largeTitle.bold()).foregroundStyle(LedgerInk.blue)
                        Label(summary.rangeText, systemImage: "calendar").font(.subheadline)
                    } else if failed {
                        Button("读取失败，重试") { Task { await load() } }
                    } else { ProgressView() }
                }
                Spacer()
                Image(systemName: "folder.badge.gearshape").font(.system(size: 54)).foregroundStyle(LedgerInk.blue)
            }.padding(.vertical, 12)
            LedgerInk.navy.frame(height: 1)
            NavigationLink {
                BackupView(store: store)
            } label: {
                TransferRow(title: "导出", hint: "保存完整账本备份，包含所有有效记录、模板和设置", icon: "archivebox")
            }.accessibilityIdentifier("data.backup")
            LedgerInk.line.frame(height: 1)
            NavigationLink {
                RestoreView(store: store)
            } label: {
                TransferRow(title: "导入", hint: "从完整备份恢复，整体替换本机数据，不合并", icon: "clock.arrow.circlepath")
            }.accessibilityIdentifier("data.restore")
            LedgerInk.navy.frame(height: 1)
        }.task(id: store.session.revision) { await load() }
    }

    private func load() async {
        failed = false
        do {
            let snapshot = try await BackupCodec.snapshot(store.days.queue)
            if !Task.isCancelled { summary = snapshot.summary }
        } catch {
            if !Task.isCancelled { failed = true; summary = nil }
        }
    }
}

struct TransferPage<Content: View>: View {
    let title: String
    var back = "返回"
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            StatisticsHeader(title: title, back: back) { Color.clear.frame(width: 48, height: 1) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16)
            }
        }
        .padding(.horizontal, 22).foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct TransferRow: View {
    let title: String
    let hint: String
    let icon: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).frame(width: 28)
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.title3.bold()).foregroundStyle(LedgerInk.navy)
                Text(hint).font(.subheadline).foregroundStyle(LedgerInk.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote)
        }
        .foregroundStyle(LedgerInk.blue).multilineTextAlignment(.leading)
        .padding(.vertical, 12).contentShape(Rectangle())
    }
}
