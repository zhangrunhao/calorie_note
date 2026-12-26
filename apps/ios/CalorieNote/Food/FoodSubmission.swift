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
    private(set) var favoriteNotice: String?

    init(perform: @escaping @MainActor (FoodChange) async throws -> Day?) {
        self.perform = perform
    }

    func prepare() {
        committed = false
        writeError = nil
        favoriteNotice = nil
    }

    func dismissFavoriteNotice() { favoriteNotice = nil }

    func addFavorite(_ draft: FoodDraft, to templates: TemplateRepository) async {
        await write {
            try await Self.saveFavorite(draft, to: templates)
            favoriteNotice = "已加入常用，未修改饮食记录"
        }
    }

    static func saveFavorite(_ draft: FoodDraft, to templates: TemplateRepository) async throws {
        let kcal = try FoodDraft.parseKcal(draft.kcalText)
        let spec = try FoodSpec(name: draft.name, kcal: kcal, category: draft.category)
        _ = try await templates.save(spec, id: nil)
    }

    func submit(_ change: FoodChange, onCommitted: (Day?) -> Void) async {
        await write {
            let day = try await perform(change)
            committed = true
            onCommitted(day)
        }
    }

    // A template write shares the form's submission lock but never commits the meal.
    private func write(_ operation: () async throws -> Void) async {
        guard !isSubmitting, !committed else { return }
        isSubmitting = true
        writeError = nil
        favoriteNotice = nil
        defer { isSubmitting = false }
        do {
            try await operation()
        } catch TemplateRepository.Failure.duplicate {
            favoriteNotice = "该食物已在常用模板中"
        } catch FoodDraft.Invalid.empty {
            writeError = "请输入名称。"
        } catch FoodDraft.Invalid.energy {
            writeError = "热量请填写有效的非负整数，或留空。"
        } catch {
            writeError = "写入失败，输入已保留，请重试。"
        }
    }
}
