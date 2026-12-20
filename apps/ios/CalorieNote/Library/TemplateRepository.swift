import Foundation
import GRDB

struct TemplateRepository: Sendable {
    enum Failure: Error { case duplicate, notFound, corruptRecord }

    private let queue: DatabaseQueue
    private let now: @Sendable () -> Int64

    init(queue: DatabaseQueue,
         now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) }) {
        self.queue = queue
        self.now = now
    }

    func list() async throws -> [FoodTemplate] {
        try await queue.read { try Self.list(db: $0) }
    }

    static func list(db database: Database) throws -> [FoodTemplate] {
        try Row.fetchAll(database, sql: """
            SELECT * FROM food_templates WHERE deleted_at IS NULL ORDER BY added_order ASC
            """).map(Self.decode)
    }

    func save(_ spec: FoodSpec, id: UUID?) async throws -> FoodTemplate {
        try await queue.write { database in
            let key: StatementArguments = [spec.name, spec.portion, spec.kcal, spec.category?.rawValue]
            let duplicate = try Int.fetchOne(database, sql: """
                SELECT 1 FROM food_templates WHERE deleted_at IS NULL
                    AND name=? AND default_portion IS ? AND default_kcal IS ? AND category_code IS ?
                    AND id COLLATE NOCASE IS NOT ? LIMIT 1
                """, arguments: key + [id?.uuidString])
            guard duplicate == nil else { throw Failure.duplicate }

            let stamp = now()
            let row: Row?
            if let id {
                row = try Row.fetchOne(database, sql: """
                    UPDATE food_templates SET name=?, default_portion=?, default_kcal=?, category_code=?, updated_at=?
                    WHERE id COLLATE NOCASE = ? AND deleted_at IS NULL RETURNING *
                    """, arguments: key + [stamp, id.uuidString])
            } else {
                row = try Row.fetchOne(database, sql: """
                    INSERT INTO food_templates(name,default_portion,default_kcal,category_code,
                                               created_at,updated_at,id,added_order)
                    SELECT ?,?,?,?,?,?,?,COALESCE(MAX(added_order), 0) + 1
                    FROM food_templates WHERE deleted_at IS NULL RETURNING *
                    """, arguments: key + [stamp, stamp, UUID().uuidString])
            }
            guard let row else { throw Failure.notFound }
            return try Self.decode(row)
        }
    }

    func delete(_ id: UUID) async throws {
        try await queue.write { database in
            let stamp = now()
            try database.execute(sql: """
                UPDATE food_templates SET deleted_at=?, updated_at=?
                WHERE id COLLATE NOCASE = ? AND deleted_at IS NULL
                """, arguments: [stamp, stamp, id.uuidString])
            guard database.changesCount == 1 else { throw Failure.notFound }
        }
    }

    private static func decode(_ row: Row) throws -> FoodTemplate {
        guard let id = UUID(uuidString: row["id"]) else { throw Failure.corruptRecord }
        let code: String? = row["category_code"]
        let category = code.flatMap(FoodCategory.init(rawValue:))
        guard code == nil || category != nil else { throw Failure.corruptRecord }
        let spec = try FoodSpec(name: row["name"], portion: row["default_portion"],
                                kcal: row["default_kcal"], category: category)
        return FoodTemplate(id: id, spec: spec, addedOrder: row["added_order"],
                            createdAt: row["created_at"], updatedAt: row["updated_at"])
    }
}
