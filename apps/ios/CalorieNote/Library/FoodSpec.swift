import Foundation

struct FoodSpec: Hashable, Sendable {
    let name: String
    let kcal: Int64?
    let category: FoodCategory?

    init(name: String, kcal: Int64?, category: FoodCategory?) throws {
        guard let name = FoodDraft.nonBlank(name) else { throw FoodDraft.Invalid.empty }
        if let kcal, kcal < 0 { throw FoodDraft.Invalid.energy }
        self.name = name
        self.kcal = kcal
        self.category = category
    }

    // SQLite groups raw text bytes; Swift String equality merges canonical equivalents.
    struct HistoryID: Hashable {
        let name: Data
        let kcal: Int64?
        let category: FoodCategory?
    }

    var historyID: HistoryID {
        HistoryID(name: Data(name.utf8), kcal: kcal, category: category)
    }

    func draft(on day: Day) -> FoodDraft {
        var draft = FoodDraft(day: day)
        draft.name = name
        draft.kcalText = kcal.map(String.init) ?? ""
        draft.category = category
        return draft
    }
}

struct FoodTemplate: Equatable, Sendable {
    let id: UUID
    let spec: FoodSpec
    let addedOrder: Int64
    let createdAt: Int64
    let updatedAt: Int64
}
