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

    init(entry: FoodEntry) {
        let values = entry.values
        day = values.day
        name = values.name ?? ""
        kcalText = values.kcal.map(String.init) ?? ""
        portion = values.portion ?? ""
        category = values.category
        note = values.note ?? ""
    }

    func validated() throws -> FoodValues {
        func nonBlank(_ text: String) -> String? {
            text.allSatisfy(\.isWhitespace) ? nil : text
        }

        let raw = kcalText.trimmingCharacters(in: .whitespacesAndNewlines)
        var kcal: Int64?
        if !raw.isEmpty {
            guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int64(raw) else {
                throw Invalid.energy
            }
            kcal = value
        }
        let validName = nonBlank(name)
        guard validName != nil || kcal != nil else { throw Invalid.empty }
        return FoodValues(day: day, name: validName, kcal: kcal, portion: nonBlank(portion),
                          category: category, note: nonBlank(note))
    }
}
