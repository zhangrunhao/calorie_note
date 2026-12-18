enum StatsMode: String, Sendable, CaseIterable {
    case auto, include, exclude
}

enum FoodCategory: String, Sendable, CaseIterable {
    case meal, fruit, snack, drink, party
    case lateNight = "late_night"
    case extraMeal = "extra_meal"
    case milk

    var title: String {
        switch self {
        case .meal: "正餐"
        case .fruit: "水果"
        case .snack: "零食"
        case .drink: "饮料"
        case .party: "聚会"
        case .lateNight: "夜宵"
        case .extraMeal: "正餐-加餐"
        case .milk: "牛奶"
        }
    }
}
