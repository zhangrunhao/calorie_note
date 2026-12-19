import Foundation

struct FoodValues: Equatable, Sendable {
    let day: Day
    let name: String?
    let kcal: Int64?
    let portion: String?
    let category: FoodCategory?
    let note: String?
}

struct FoodDraft: Equatable, Sendable {
    enum Invalid: Error { case empty, energy }
    var day: Day
    var name = ""
    var kcalText = ""
    var portion = ""
    var category: FoodCategory?
    var note = ""

    init(day: Day) { self.day = day }

    static func new(named name: String, on day: Day) -> FoodDraft {
        var draft = FoodDraft(day: day)
        draft.name = name
        return draft
    }

    static func quick(_ text: String, on day: Day) -> FoodDraft? {
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              (try? parseKcal(text)) != nil else { return nil }
        var draft = FoodDraft(day: day)
        draft.kcalText = text
        return draft
    }

    init(entry: FoodEntry) {
        let values = entry.values
        day = values.day
        name = values.name ?? ""
        kcalText = values.kcal.map(String.init) ?? ""
        portion = values.portion ?? ""
        category = values.category
        note = values.note ?? ""
    }

    static func nonBlank(_ text: String) -> String? {
        text.allSatisfy(\.isWhitespace) ? nil : text
    }

    static func parseKcal(_ text: String) throws -> Int64? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int64(raw) else {
            throw Invalid.energy
        }
        return value
    }

    func validated() throws -> FoodValues {
        let kcal = try Self.parseKcal(kcalText)
        let validName = Self.nonBlank(name)
        guard validName != nil || kcal != nil else { throw Invalid.empty }
        return FoodValues(day: day, name: validName, kcal: kcal, portion: Self.nonBlank(portion),
                          category: category, note: Self.nonBlank(note))
    }
}
