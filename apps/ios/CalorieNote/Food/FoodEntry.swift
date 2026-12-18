import Foundation

struct FoodEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let values: FoodValues
    let createdAt: Int64
    let updatedAt: Int64
}
