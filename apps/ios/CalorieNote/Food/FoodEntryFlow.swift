import Foundation
import Observation

enum FoodEntryGroup { case template, history }
enum FoodEntryDestination { case home, stay, restoreSearch, resetSearch }

enum FoodEntrySource {
    case new
    case prefill(FoodEntryGroup, FoodSpec)
    case quick(FoodEntryGroup, FoodSpec)

    func destination(continuous: Bool) -> FoodEntryDestination {
        guard continuous else { return .home }
        switch self {
        case .new: return .resetSearch
        case .prefill: return .restoreSearch
        case .quick: return .stay
        }
    }

    func draft(query: String, day: Day) -> FoodDraft {
        switch self {
        case .new: .new(named: FoodDraft.nonBlank(query) ?? "", on: day)
        case .prefill(_, let spec), .quick(_, let spec): spec.draft(on: day)
        }
    }
}

struct FoodEntryForm: Identifiable {
    enum Focus { case name, kcal }
    let id = UUID()
    let source: FoodEntrySource
    let draft: FoodDraft
    let focus: Focus
    let wasSearching: Bool
}

enum FoodEntryBusy: Equatable {
    case quick(FoodEntryGroup, FoodSpec.HistoryID)
    case submit, favorite
    case promote(FoodSpec.HistoryID)
}

@MainActor @Observable
final class FoodEntryFlow {
    let day: Day
    let notices = FoodEntryNotices()
    var busy: FoodEntryBusy?
    private(set) var restoreFocus = true
    private(set) var continuous = false
    private(set) var form: FoodEntryForm?

    init(day: Day) { self.day = day }

    func toggleContinuous() {
        guard busy == nil else { return }
        continuous.toggle()
    }

    func open(_ source: FoodEntrySource, query: String, focus: FoodEntryForm.Focus, searching: Bool) {
        guard form == nil, busy == nil else { return }
        if case .quick = source { return }
        form = FoodEntryForm(source: source, draft: source.draft(query: query, day: day),
                             focus: focus, wasSearching: searching)
    }

    func cancelForm(id: UUID) {
        guard form?.id == id, busy == nil else { return }
        closeForm(reset: false)
    }

    func closeForm(reset: Bool) {
        guard let form else { return }
        restoreFocus = reset || form.wasSearching
        self.form = nil
    }
}
