import SwiftUI

struct PeriodDetailView: View {
    @Environment(LedgerStore.self) private var store
    let model: StatisticsModel
    let id: Day

    var body: some View {
        VStack(spacing: 0) {
            StatisticsHeader(title: model.period == .day ? "当日明细" : model.period.title + "明细", back: "统计") {
                Color.clear.frame(width: 48, height: 1)
            }
            StatisticsContent(model: model) {
                if let row = model.rows.first(where: { $0.id == id }) {
                    PeriodSummaryView(row: row, model: model)
                    LedgerInk.navy.frame(height: 1)
                    if model.period == .day {
                        ScrollView { MealBreakdown(day: id) }
                    } else {
                        DailyStatisticsList(model: model, days: row.days)
                        LedgerInk.line.frame(height: 1)
                        PeriodReviewActions(store: store, range: row.range)
                    }
                }
            }
        }
        .padding(.horizontal, 22).foregroundStyle(LedgerInk.navy)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct PeriodSummaryView: View {
    let row: PeriodRow
    let model: StatisticsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(model.period == .week ? row.range.dateLabel : row.title(for: model.period)).font(.headline)
                Spacer()
                if row.range.contains(model.session.today) {
                    Text(model.period == .day ? "今天" : "本" + model.period.title).foregroundStyle(LedgerInk.blue)
                } else if model.period == .week, row.range == (try? Periods.previousWeek(today: model.session.today)) {
                    Text("上周").foregroundStyle(LedgerInk.blue)
                }
            }.font(.subheadline.bold())
            if model.period == .day, let summary = row.days.first {
                HStack {
                    StatAmount(title: "已知摄入", amount: row.amount)
                    Spacer()
                    ModeMenu(summary: summary, model: model)
                }
                if summary.unknown > 0 {
                    Text("\(summary.unknown) 笔未填热量").font(.caption).foregroundStyle(LedgerInk.amber)
                }
            } else {
                AverageSummary(value: row.value, count: row.count, total: row.days.count)
            }
        }.padding(.vertical, 14)
    }
}

struct AverageSummary: View {
    let value: Decimal?
    let count: Int
    let total: Int

    var body: some View {
        HStack(alignment: .bottom) {
            StatAmount(title: "日均摄入", amount: value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—")
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 5) {
                Text("计入天数").font(.subheadline).foregroundStyle(LedgerInk.muted)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(String(count)).font(.title.bold())
                    Text("/ \(total) 天").font(.subheadline).foregroundStyle(LedgerInk.muted)
                }
                .monospacedDigit().accessibilityElement(children: .ignore)
                .accessibilityLabel("计入 \(count) 天").accessibilityIdentifier("stats.count")
            }
        }
    }
}

private struct StatAmount: View {
    let title: String
    let amount: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline).foregroundStyle(LedgerInk.muted)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(amount).font(.system(size: 42, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.4).accessibilityIdentifier("stats.mean")
                Text("kcal").font(.footnote.bold())
            }.foregroundStyle(LedgerInk.blue)
        }
    }
}

struct DailyStatisticsList: View {
    let model: StatisticsModel
    let days: [DaySummary]
    @State private var expanded = Set<Day>()

    var body: some View {
        HStack {
            Text("日期").frame(maxWidth: .infinity, alignment: .leading)
            Text("热量 (kcal)")
            Text("统计状态").frame(width: 108, alignment: .trailing)
        }.font(.footnote).foregroundStyle(LedgerInk.muted).padding(.vertical, 10)
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(days, id: \.day) { summary in
                    let day = summary.day
                    let open = expanded.contains(day)
                    VStack(spacing: 0) {
                        LedgerInk.line.frame(height: 1)
                        HStack {
                            Button {
                                if open { expanded.remove(day) } else { expanded.insert(day) }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: open ? "chevron.down" : "chevron.right")
                                        .font(.caption.bold()).foregroundStyle(LedgerInk.blue).frame(width: 12)
                                    Text("\(day.month)/\(day.day)").font(.subheadline.bold())
                                    Text(day == model.session.today ? "今天" : day.weekdayLabel)
                                        .font(.caption).foregroundStyle(LedgerInk.muted)
                                }.lineLimit(1).minimumScaleFactor(0.75)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("stats.expand.\(day.iso)")
                            .accessibilityValue(open ? "已展开" : "已收起")
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(summary.known?.formatted() ?? "—").font(.headline).monospacedDigit()
                                    .foregroundStyle(summary.included ? LedgerInk.navy : LedgerInk.muted)
                                    .lineLimit(1).minimumScaleFactor(0.5)
                                if summary.unknown > 0 {
                                    Text("\(summary.unknown) 笔未填").font(.caption2).foregroundStyle(LedgerInk.amber)
                                }
                            }
                            ModeMenu(summary: summary, model: model).frame(width: 108, alignment: .trailing)
                        }
                        if open { MealBreakdown(day: day).padding(.bottom, 8) }
                    }
                }
            }
        }
    }
}

private struct ModeMenu: View {
    let summary: DaySummary
    let model: StatisticsModel

    private var title: String {
        switch summary.mode {
        case .auto: summary.included ? "自动·计入" : "自动·不计"
        case .include: summary.included ? "计入" : "计入·无值"
        case .exclude: "排除"
        }
    }

    var body: some View {
        Menu {
            ForEach(StatsMode.allCases, id: \.self) { mode in
                Button {
                    guard mode != summary.mode else { return }
                    model.session.writes.enqueue { await model.setMode(mode, on: summary.day) }
                } label: {
                    let label = [StatsMode.auto: "自动", .include: "计入", .exclude: "排除"][mode] ?? ""
                    if mode == summary.mode { Label(label, systemImage: "checkmark") } else { Text(label) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }.frame(minHeight: 44).foregroundStyle(summary.mode == .exclude ? LedgerInk.amber : LedgerInk.blue)
        }
        .disabled(model.saving.contains(summary.day))
        .accessibilityLabel(title).accessibilityIdentifier("stats.mode.\(summary.day.iso)")
    }
}

private struct MealBreakdown: View {
    @Environment(LedgerStore.self) private var store
    let day: Day
    @State private var meals: [FoodEntry]?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 6) {
            if failed {
                Button("读取饮食失败，重新加载") { attempt += 1 }
            } else if let meals {
                if meals.isEmpty {
                    Text("当天没有饮食记录").foregroundStyle(LedgerInk.muted)
                } else {
                    HStack {
                        Text("食物")
                        Spacer()
                        Text("份量")
                        Text("热量 (kcal)").frame(width: 85, alignment: .trailing)
                    }.font(.caption).foregroundStyle(LedgerInk.muted)
                    ForEach(meals) { item in
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.values.name ?? "未命名").frame(maxWidth: .infinity, alignment: .leading)
                            Text(item.values.portion ?? "—").foregroundStyle(LedgerInk.muted)
                            Text(item.values.kcal?.formatted() ?? "未填").monospacedDigit()
                                .frame(width: 85, alignment: .trailing)
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .font(.subheadline).frame(maxWidth: .infinity).padding(10)
        .background(LedgerInk.blue.opacity(0.06))
        .overlay(alignment: .leading) { LedgerInk.blue.opacity(0.55).frame(width: 2) }
        .task(id: [store.session.revision, attempt]) {
            failed = false
            do {
                let entries = try await store.days.food.entries(on: day)
                if !Task.isCancelled { meals = entries }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
