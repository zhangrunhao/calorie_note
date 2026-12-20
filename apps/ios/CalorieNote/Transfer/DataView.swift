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
                ReviewRangeView(store: store)
            } label: {
                TransferRow(title: "复盘导出", hint: "按日期导出，供分析，不可恢复", icon: "chart.xyaxis.line")
            }.accessibilityIdentifier("data.review")
            LedgerInk.line.frame(height: 1)
            NavigationLink {
                BackupView(store: store)
            } label: {
                TransferRow(title: "完整备份", hint: "保存所有有效记录、模板和设置", icon: "archivebox")
            }.accessibilityIdentifier("data.backup")
            LedgerInk.line.frame(height: 1)
            NavigationLink {
                RestoreView(store: store)
            } label: {
                TransferRow(title: "恢复数据", hint: "从备份文件恢复，整体替换本机数据", icon: "clock.arrow.circlepath")
            }.accessibilityIdentifier("data.restore")
            LedgerInk.navy.frame(height: 1)
            Label("复盘和备份有什么区别？", systemImage: "info.circle").font(.headline)
            Text("复盘文件只含所选日期的记录与统计。换机或找回账本，请使用完整备份。")
                .font(.subheadline).foregroundStyle(LedgerInk.muted)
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

private struct ReviewRangeView: View {
    @State private var model: ReviewModel

    init(store: LedgerStore) {
        _model = State(initialValue: ReviewModel(statistics: store.statistics,
                                                 make: ReviewExport(days: store.days).make))
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            StatisticsHeader(title: "复盘导出", back: "返回") { Color.clear.frame(width: 48, height: 1) }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Image(systemName: "doc.text").font(.largeTitle).foregroundStyle(LedgerInk.blue)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("选择日期范围").font(.headline)
                            Text("一份文件，包含原始记录和热量统计。")
                                .font(.footnote).foregroundStyle(LedgerInk.muted)
                        }
                    }.padding(.vertical, 6)
                    LedgerInk.line.frame(height: 1)
                    datePicker("开始日期", day: $model.start, id: "from")
                    LedgerInk.line.frame(height: 1)
                    datePicker("结束日期", day: $model.end, id: "to")
                    LedgerInk.line.frame(height: 1)
                    HStack {
                        if model.invalidRange {
                            Text("结束日期不能早于开始日期。").foregroundStyle(.red)
                        } else if let file = model.file {
                            Text("共 \(file.dayCount) 天，含起止日期").foregroundStyle(LedgerInk.muted)
                        } else if model.busy {
                            ProgressView()
                        }
                        Spacer()
                        Button(action: model.previousWeek) {
                            Label("上周", systemImage: "arrow.counterclockwise").frame(minHeight: 44)
                        }.foregroundStyle(LedgerInk.blue).accessibilityIdentifier("review.lastWeek")
                    }.font(.subheadline)
                    if let file = model.file { inventory(file) }
                }.padding(.vertical, 12)
            }
            ReviewExportView(model: model)
        }
        .padding(.horizontal, 22).foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: model.refreshKey) { await model.prepare() }
    }

    // The DatePicker needs an instant. Both conversions use the same Gregorian UTC calendar.
    private func datePicker(_ label: String, day: Binding<Day>, id: String) -> some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let value = day.wrappedValue
        let components = DateComponents(year: value.year, month: value.month, day: value.day)
        let selection = Binding<Date>(get: { calendar.date(from: components) ?? .distantPast },
                                      set: { day.wrappedValue = Day.local($0, zone: .gmt) })
        return DatePicker(label, selection: selection, displayedComponents: .date)
            .environment(\.calendar, calendar).environment(\.timeZone, .gmt)
            .datePickerStyle(.compact).accessibilityIdentifier("review.\(id)")
    }

    @ViewBuilder private func inventory(_ file: ReviewFile) -> some View {
        LedgerInk.navy.frame(height: 1)
        item("饮食明细", icon: "fork.knife", value: "\(file.foodCount) 笔")
        item("晨重与晚重", icon: "scalemass", value: "\(file.weightCount) 笔")
        item("每日详情", icon: "note.text", value: "\(file.dayCount) 天")
        item("热量汇总", icon: "chart.xyaxis.line", value: "\(file.weekCount) 周 · \(file.monthCount) 个月")
        LedgerInk.navy.frame(height: 1)
        AverageSummary(value: file.average, count: file.includedDays, total: file.dayCount)
        Text("每日详情含睡眠、运动和备注。保留空白日，周、月均值只计算所选日期。")
            .font(.footnote).foregroundStyle(LedgerInk.muted)
    }

    private func item(_ title: String, icon: String, value: String) -> some View {
        HStack {
            Label(title, systemImage: icon).foregroundStyle(LedgerInk.muted)
            Spacer()
            Text(value).monospacedDigit()
        }.font(.subheadline).padding(.vertical, 3)
    }
}
