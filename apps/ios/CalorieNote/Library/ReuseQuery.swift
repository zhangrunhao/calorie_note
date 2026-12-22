import GRDB

struct ReuseResults: Equatable, Sendable {
    let templates: [FoodTemplate]
    let history: [FoodSpec]

    private struct RowLabel: Hashable {
        let name: String
        let kcal: Int64?
    }

    private let ambiguous: Set<RowLabel>

    init(templates: [FoodTemplate], history: [FoodSpec]) {
        self.templates = templates
        self.history = history
        var seen = Set<RowLabel>()
        var repeated = Set<RowLabel>()
        for item in templates.map(\.spec) + history {
            let label = RowLabel(name: item.name, kcal: item.kcal)
            if !seen.insert(label).inserted { repeated.insert(label) }
        }
        ambiguous = repeated
    }

    func subtitle(for item: FoodSpec) -> String? {
        guard ambiguous.contains(RowLabel(name: item.name, kcal: item.kcal)) else { return nil }
        return item.category?.title ?? "未分类"
    }
}

struct ReuseQuery: Sendable {
    let queue: DatabaseQueue

    func search(_ text: String) async throws -> ReuseResults {
        let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return try await queue.read { database in
            // Older templates may differ only in the now-hidden portion. Keep the first for reuse.
            var seen = Set<FoodSpec.HistoryID>()
            func matches(_ spec: FoodSpec) -> Bool {
                if terms.isEmpty || spec.name.contains(text) { return true }
                let name = spec.name.filter { !$0.isWhitespace }
                return terms.allSatisfy { name.contains($0) }
            }
            let templates = try TemplateRepository.list(db: database).filter {
                matches($0.spec) && seen.insert($0.spec.historyID).inserted
            }
            let history = try Self.history(db: database).filter(matches)
            return ReuseResults(templates: templates, history: history)
        }
    }

    private static func history(db database: Database) throws -> [FoodSpec] {
        try Row.fetchAll(database, sql: """
            SELECT e.name, e.kcal, e.category_code
            FROM food_entries e
            WHERE e.deleted_at IS NULL AND e.name IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1 FROM food_templates t
                    WHERE t.deleted_at IS NULL
                        AND t.name IS e.name
                        AND t.default_kcal IS e.kcal AND t.category_code IS e.category_code
                )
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
