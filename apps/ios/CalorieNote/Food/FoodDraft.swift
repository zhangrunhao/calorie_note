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
    var category: FoodCategory?
    var note = ""

    init(day: Day) { self.day = day }

    static func new(named name: String, on day: Day) -> FoodDraft {
        var draft = FoodDraft(day: day)
        draft.name = name
        return draft
    }

    var canSubmit: Bool { Self.nonBlank(name) != nil }

    init(entry: FoodEntry) {
        let values = entry.values
        day = values.day
        name = values.name ?? ""
        kcalText = values.kcal.map(String.init) ?? ""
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
        guard let validName = Self.nonBlank(name) else { throw Invalid.empty }
        let kcal = try Self.parseKcal(kcalText)
        return FoodValues(day: day, name: validName, kcal: kcal, portion: nil,
                          category: category, note: Self.nonBlank(note))
    }
}
