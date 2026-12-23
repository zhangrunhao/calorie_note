import Foundation
import GRDB

struct TemplateRepository: Sendable {
    enum Failure: Error { case duplicate, notFound, corruptRecord, invalidOrder }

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
            let key: StatementArguments = [spec.name, spec.kcal, spec.category?.rawValue]
            let duplicate = try Int.fetchOne(database, sql: """
                SELECT 1 FROM food_templates WHERE deleted_at IS NULL
                    AND name=? AND default_kcal IS ? AND category_code IS ?
                    AND id COLLATE NOCASE IS NOT ? LIMIT 1
                """, arguments: key + [id?.uuidString])
            guard duplicate == nil else { throw Failure.duplicate }

            let stamp = now()
            let row: Row?
            if let id {
                row = try Row.fetchOne(database, sql: """
                    UPDATE food_templates SET name=?, default_kcal=?, category_code=?, updated_at=?
                    WHERE id COLLATE NOCASE = ? AND deleted_at IS NULL RETURNING *
                    """, arguments: key + [stamp, id.uuidString])
            } else {
                let current = try Self.list(db: database)
                try Self.assignOrder(current.map(\.id), current: current, start: 2, db: database)
                row = try Row.fetchOne(database, sql: """
                    INSERT INTO food_templates(name,default_kcal,category_code,created_at,updated_at,id,added_order)
                    VALUES (?,?,?,?,?,?,1) RETURNING *
                    """, arguments: key + [stamp, stamp, UUID().uuidString])
            }
            guard let row else { throw Failure.notFound }
            return try Self.decode(row)
        }
    }

    func reorder(_ ids: [UUID], expected: [UUID]) async throws {
        try await queue.write { database in
            let current = try Self.list(db: database)
            guard current.map(\.id) == expected, ids.count == expected.count,
                  Set(ids) == Set(expected) else { throw Failure.invalidOrder }
            try Self.assignOrder(ids, current: current, start: 1, db: database)
        }
    }

    private static func assignOrder(_ ids: [UUID], current: [FoodTemplate], start: Int64,
                                    db database: Database) throws {
        // Reserve the final range (including a possible new first row), never increment a stored order.
        let occupied = Set(current.map(\.addedOrder))
        var next = start + Int64(ids.count)
        var temporary = [UUID: Int64]()
        let update = try database.makeStatement(sql: """
            UPDATE food_templates SET added_order=? WHERE added_order=? AND deleted_at IS NULL
            """)
        for item in current {
            while occupied.contains(next) { next += 1 }
            try update.execute(arguments: [next, item.addedOrder])
            guard database.changesCount == 1 else { throw Failure.invalidOrder }
            temporary[item.id] = next
            next += 1
        }
        for (offset, id) in ids.enumerated() {
            guard let order = temporary.removeValue(forKey: id) else { throw Failure.invalidOrder }
            try update.execute(arguments: [start + Int64(offset), order])
            guard database.changesCount == 1 else { throw Failure.invalidOrder }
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
        let spec = try FoodSpec(name: row["name"], kcal: row["default_kcal"], category: category)
        return FoodTemplate(id: id, spec: spec, addedOrder: row["added_order"],
                            createdAt: row["created_at"], updatedAt: row["updated_at"])
    }
}
