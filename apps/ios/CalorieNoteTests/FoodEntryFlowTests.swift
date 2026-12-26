import Foundation
import Testing

@MainActor
struct FoodEntryFlowTests {
    @Test(arguments: [false, true]) func destinations(continuous: Bool) throws {
        let day = try Day("2026-05-02")
        let spec = try FoodSpec(name: " 牛奶 ", kcal: 0, category: .milk)
        let cases: [(FoodEntrySource, FoodEntryDestination)] = [
            (.new, .resetSearch), (.prefill(.template, spec), .restoreSearch),
            (.prefill(.history, spec), .restoreSearch), (.quick(.template, spec), .stay),
            (.quick(.history, spec), .stay)
        ]
        for (source, destination) in cases {
            #expect(source.destination(continuous: continuous) == (continuous ? destination : .home))
            #expect(source.draft(query: spec.name, day: day).name == spec.name)
        }
        #expect(FoodEntrySource.new.draft(query: " \t", day: day).name.isEmpty)
    }

    @Test func switchAndCancel() throws {
        let day = try Day("2026-05-02")
        let flow = FoodEntryFlow(day: day)
        let spec = try FoodSpec(name: "牛奶", kcal: 0, category: .milk)
        flow.open(.prefill(.history, spec), query: "奶", focus: .kcal, searching: false)
        let form = try #require(flow.form)
        flow.toggleContinuous()
        #expect(flow.continuous && flow.form?.id == form.id)
        #expect(form.focus == .kcal && !form.wasSearching && form.draft == spec.draft(on: day))
        flow.cancelForm(id: form.id)
        #expect(flow.form == nil && flow.continuous)
        flow.open(.new, query: " 500 ", focus: .name, searching: true)
        flow.cancelForm(id: form.id)
        #expect(flow.form?.draft.name == " 500 " && flow.form?.wasSearching == true)
    }
}
