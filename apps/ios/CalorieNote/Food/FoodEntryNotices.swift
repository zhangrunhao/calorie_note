import Foundation
import Observation

struct FoodEntryNotice: Identifiable {
    let id = UUID()
    let text: String
    let source: FoodEntrySource?
    let number: Int?
    let level: Level?
    let failure: String?
    let deadline: ContinuousClock.Instant

    static func success(name: String, source: FoodEntrySource, number: Int?, level: Level?) -> Self {
        var message = "已添加 · \(name)"
        if let number { message += " · 本次第 \(number) 笔" }
        if let level { message += " · \(level.title)" }
        return Self(text: message, source: source, number: number, level: level, failure: nil,
                    deadline: .now + .seconds(4))
    }
}

@MainActor @Observable
final class FoodEntryNotices {
    private(set) var items: [FoodEntryNotice] = []
    private(set) var count = 0

    func succeed(name: String, source: FoodEntrySource, level: Level?) {
        count += 1
        items.append(.success(name: name, source: source, number: count, level: level))
    }

    func showPromotion(_ message: String) {
        items.append(FoodEntryNotice(text: message, source: nil, number: nil, level: nil, failure: nil,
                                     deadline: .now + .seconds(3)))
    }

    func fail(draft: FoodDraft, source: FoodEntrySource, error: Error, candidates: ReuseResults,
              now: ContinuousClock.Instant = .now) {
        let reason: String
        switch error {
        case FoodDraft.Invalid.empty: reason = "请输入名称后重试"
        case FoodDraft.Invalid.energy: reason = "热量请填写有效的非负整数，或留空后重试"
        default: reason = "请重试"
        }
        var name = FoodDraft.nonBlank(draft.name) ?? "饮食"
        if case .quick(_, let spec) = source {
            let other = { (item: FoodSpec) in item.name == spec.name && item != spec }
            if candidates.templates.contains(where: { other($0.spec) }) || candidates.history.contains(where: other) {
                let energy = spec.kcal.map { "\($0) kcal" } ?? "热量未填"
                name += "（\(energy) · \(spec.category?.title ?? "未分类")）"
            }
        }
        items.append(FoodEntryNotice(text: "\(name)添加失败，\(reason)", source: source, number: nil, level: nil,
                                     failure: reason, deadline: now + .seconds(4)))
    }

    func dismiss(id: UUID) {
        items.removeAll { $0.id == id }
    }
}
