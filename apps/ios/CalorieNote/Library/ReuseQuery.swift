import GRDB

struct ReuseResults: Equatable, Sendable {
    let templates: [FoodTemplate]
    let history: [FoodSpec]
}

struct ReuseQuery: Sendable {
    let queue: DatabaseQueue

    func search(_ text: String) async throws -> ReuseResults {
        let all = try await queue.read { db in
            try ReuseResults(templates: TemplateRepository.list(db: db), history: Self.history(db: db))
        }
        let compact = text.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { return all }

        func matches(_ spec: FoodSpec) -> Bool {
            let portion = spec.portion ?? ""
            if spec.name.contains(text) || portion.contains(text) { return true }
            return (spec.name + portion).filter { !$0.isWhitespace }.contains(compact)
        }
        return ReuseResults(templates: all.templates.filter { matches($0.spec) },
                            history: all.history.filter(matches))
    }

    private static func history(db: Database) throws -> [FoodSpec] {
        try Row.fetchAll(db, sql: """
            SELECT e.name, e.portion, e.kcal, e.category_code
            FROM food_entries e
            WHERE e.deleted_at IS NULL AND e.name IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1 FROM food_templates t
                    WHERE t.deleted_at IS NULL
                        AND t.name IS e.name AND t.default_portion IS e.portion
                        AND t.default_kcal IS e.kcal AND t.category_code IS e.category_code
                )
            GROUP BY e.name, e.portion, e.kcal, e.category_code
            ORDER BY MAX(e.created_at) DESC
            """).map { row in
                let code: String? = row["category_code"]
                let category = code.flatMap(FoodCategory.init(rawValue:))
                guard code == nil || category != nil else { throw FoodRepository.Failure.corruptRecord }
                return try FoodSpec(name: row["name"], portion: row["portion"], kcal: row["kcal"], category: category)
            }
    }
}
