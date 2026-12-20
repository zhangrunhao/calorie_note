import Testing

struct FoodDraftTests {
    @Test func nameRequired() throws {
        let day = try Day("2026-04-01")
        var draft = FoodDraft.new(named: "　\n ", on: day)
        for kcal in ["", "0", "500"] {
            draft.kcalText = kcal
            #expect(throws: FoodDraft.Invalid.empty) { try draft.validated() }
        }
        let values = try FoodDraft.new(named: "500", on: day).validated()
        #expect(values.name == "500" && values.kcal == nil)
    }

    @Test func draftValidation() throws {
        var draft = FoodDraft.new(named: "牛奶 500ml", on: try Day("2026-04-01"))
        let item = try draft.validated()
        #expect(item.name == draft.name && item.portion == nil && item.kcal == nil)
        draft.kcalText = "0"
        #expect(try draft.validated().kcal == 0)
        draft.kcalText = "150"
        #expect(try draft.validated().kcal == 150)
    }

    @Test(arguments: ["-1", "1.5", "1e3", "9223372036854775808", "12 3"])
    func invalidEnergyDoesNotBecomeUnknown(_ text: String) throws {
        var draft = FoodDraft.new(named: "样例", on: try Day("2026-01-01"))
        draft.kcalText = text
        #expect(throws: FoodDraft.Invalid.energy) { try draft.validated() }
        #expect(draft.kcalText == text)
    }
}
