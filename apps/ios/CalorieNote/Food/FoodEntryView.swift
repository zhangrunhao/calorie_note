import SwiftUI

struct FoodEntryView: View {
    @Environment(LedgerSession.self) private var session
    @Environment(FoodSubmission.self) private var submission
    @State private var presentingForm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("记录饮食")
                .font(.custom("STSongti-SC-Bold", size: 31, relativeTo: .title))
                .padding(.top, 14)
            DayBar(selection: Binding(get: { session.selectedDay }, set: session.select), today: session.today)
                .padding(.vertical, 5)
            Rectangle().frame(height: 2)
            Button {
                submission.prepare()
                presentingForm = true
            } label: {
                Label("新建饮食记录", systemImage: "plus")
                    .font(.headline).foregroundStyle(LedgerInk.blue)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("food.new")
            LedgerInk.line.frame(height: 1)
            ScrollView {
                if let snapshot = session.snapshot {
                    LedgerRows(entries: snapshot.entries)
                } else {
                    LedgerLoadStatus()
                }
            }
            .id(session.selectedDay)
            LedgerInk.navy.frame(height: 1.5)
            HStack {
                if let summary = session.snapshot?.summary {
                    CalorieSummaryView(summary: summary, compact: true)
                }
                Spacer(minLength: 4)
                Button("完成", action: session.finishEntry)
                    .buttonStyle(LedgerAction())
                    .frame(width: 110)
                    .accessibilityIdentifier("entry.done")
            }
            .padding(.vertical, 12)
        }
        .foregroundStyle(LedgerInk.navy)
        .padding(.horizontal, 22)
        .background(LedgerInk.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $presentingForm) {
            FoodForm(draft: FoodDraft(day: session.selectedDay), editingID: nil, onCommitted: session.didWrite)
        }
    }
}
