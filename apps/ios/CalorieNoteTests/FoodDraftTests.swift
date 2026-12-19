import Testing

struct FoodDraftTests {
    @Test func newVersusQuick() throws {
        let day = try Day("2026-04-01")
        let draft = FoodDraft.new(named: "牛奶 500ml", on: day)
        #expect(draft.name == "牛奶 500ml" && draft.portion.isEmpty)
        let numeric = FoodDraft.new(named: "500", on: day)
        #expect(numeric.name == "500" && numeric.kcalText.isEmpty)
        let eligible = ["0", "-1", "1.5", "9223372036854775808", ""].map {
            FoodDraft.quick($0, on: day) != nil
        }
        #expect(eligible == [true, false, false, false, false])
        #expect(["+1", " 1", "1 ", "５００"].allSatisfy { FoodDraft.quick($0, on: day) == nil })
        let quick = try #require(FoodDraft.quick("500", on: day))
        #expect(quick.name.isEmpty && quick.kcalText == "500")
        #expect(draft.day == day && quick.day == day)
    }

    @Test func draftValidation() throws {
        var draft = FoodDraft(day: try Day("2026-04-01"))
        draft.name = "　\n "
        draft.portion = "半碗"
        #expect(throws: FoodDraft.Invalid.empty) { try draft.validated() }
        draft.kcalText = "0"
        let zero = try draft.validated()
        #expect(zero.kcal == 0 && zero.name == nil)
        #expect(zero.portion == "半碗")
        draft.name = "牛奶 500ml"
        draft.portion = ""
        draft.kcalText = ""
        let item = try draft.validated()
        #expect(item.name == "牛奶 500ml" && item.portion == nil && item.kcal == nil)
        draft.kcalText = "150"
        draft.portion = " 半碗 "
        let changed = try draft.validated()
        #expect(changed.kcal == 150 && changed.portion == " 半碗 ")
    }

    @Test(arguments: ["-1", "1.5", "1e3", "9223372036854775808", "12 3"])
    func invalidEnergyDoesNotBecomeUnknown(_ text: String) throws {
        var draft = FoodDraft(day: try Day("2026-01-01"))
        draft.name = "样例"
        draft.kcalText = text
        #expect(throws: FoodDraft.Invalid.energy) { try draft.validated() }
        #expect(draft.kcalText == text)
    }
}
