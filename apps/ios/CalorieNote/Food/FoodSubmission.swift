import Foundation
import Observation

enum FoodChange: Sendable {
    case save(FoodDraft, id: UUID?)
    case delete(UUID)

    func perform(using food: FoodRepository) async throws -> Day? {
        switch self {
        case let .save(draft, id):
            return try await food.save(draft, id: id).values.day
        case let .delete(id):
            try await food.delete(id)
            return nil
        }
    }
}

@MainActor @Observable
final class FoodSubmission {
    private let perform: @MainActor (FoodChange) async throws -> Day?
    private var committed = false
    private(set) var isSubmitting = false
    private(set) var writeError: String?

    init(perform: @escaping @MainActor (FoodChange) async throws -> Day?) {
        self.perform = perform
    }

    func prepare() {
        committed = false
        writeError = nil
    }

    func submit(_ change: FoodChange, onCommitted: (Day?) -> Void) async {
        guard !isSubmitting, !committed else { return }
        isSubmitting = true
        writeError = nil
        defer { isSubmitting = false }
        do {
            let day = try await perform(change)
            committed = true
            onCommitted(day)
        } catch FoodDraft.Invalid.empty {
            writeError = "请输入名称或热量，至少填写一项。"
        } catch FoodDraft.Invalid.energy {
            writeError = "热量请填写有效的非负整数，或留空。"
        } catch {
            writeError = "写入失败，输入已保留，请重试。"
        }
    }
}
