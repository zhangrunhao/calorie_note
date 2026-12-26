import GRDB

struct ReuseResults: Equatable, Sendable {
    let templates: [FoodTemplate]
    let history: [FoodSpec]

    private struct RowLabel: Hashable {
        let name: String
        let kcal: Int64?
    }

    // Keep even template-hidden rows in their original order until the user changes the query.
    private let candidates: [FoodSpec]
    private let ambiguous: Set<RowLabel>

    init(templates: [FoodTemplate], history: [FoodSpec]) {
        self.templates = templates
        candidates = history
        let hidden = Set(templates.map(\.spec.historyID))
        self.history = history.filter { !hidden.contains($0.historyID) }
        var seen = Set<RowLabel>()
        var repeated = Set<RowLabel>()
        for item in templates.map(\.spec) + self.history {
            let label = RowLabel(name: item.name, kcal: item.kcal)
            if !seen.insert(label).inserted { repeated.insert(label) }
        }
        ambiguous = repeated
    }

    func replacingTemplates(_ templates: [FoodTemplate]) -> Self {
        Self(templates: templates, history: candidates)
    }

    func subtitle(for item: FoodSpec) -> String? {
        guard ambiguous.contains(RowLabel(name: item.name, kcal: item.kcal)) else { return nil }
        return item.category?.title ?? "未分类"
    }
}

struct ReuseQuery: Sendable {
    let queue: DatabaseQueue

    func search(_ text: String) async throws -> ReuseResults {
        let characters = Set(text.filter { !$0.isWhitespace })
        return try await queue.read { database in
            let templates = try Self.matching(TemplateRepository.list(db: database), characters: characters)
            let history = try Self.history(db: database).filter { characters.isSubset(of: $0.name) }
            return ReuseResults(templates: templates, history: history)
        }
    }

    static func matching(_ templates: [FoodTemplate], characters: Set<Character>) -> [FoodTemplate] {
        // Older templates may differ only in the now-hidden portion. Keep the first for reuse.
        var seen = Set<FoodSpec.HistoryID>()
        return templates.filter {
            characters.isSubset(of: $0.spec.name) && seen.insert($0.spec.historyID).inserted
        }
    }

    private static func history(db database: Database) throws -> [FoodSpec] {
        try Row.fetchAll(database, sql: """
            SELECT e.name, e.kcal, e.category_code
            FROM food_entries e
            WHERE e.deleted_at IS NULL AND e.name IS NOT NULL
            GROUP BY e.name, e.kcal, e.category_code
            ORDER BY MAX(e.created_at) DESC
            """).map { row in
                let code: String? = row["category_code"]
                let category = code.flatMap(FoodCategory.init(rawValue:))
                guard code == nil || category != nil else { throw FoodRepository.Failure.corruptRecord }
                return try FoodSpec(name: row["name"], kcal: row["kcal"], category: category)
            }
    }
}
