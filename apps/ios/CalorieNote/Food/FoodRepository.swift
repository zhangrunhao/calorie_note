import Foundation
import GRDB

struct FoodRepository: Sendable {
    enum Failure: Error { case notFound, corruptRecord }

    private let queue: DatabaseQueue
    private let now: @Sendable () -> Int64
    private let nextID: @Sendable () -> UUID

    init(queue: DatabaseQueue,
         now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) },
         nextID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.queue = queue
        self.now = now
        self.nextID = nextID
    }

    func save(_ draft: FoodDraft, id: UUID?) async throws -> FoodEntry {
        let values = try draft.validated()
        return try await queue.write { database in
            let stamp = now()
            let args: StatementArguments = [values.day.iso, values.name, values.kcal, values.portion,
                                            values.category?.rawValue, values.note, stamp]
            let row: Row?
            if let id {
                row = try Row.fetchOne(database, sql: """
                    UPDATE food_entries SET record_date=?, name=?, kcal=?, portion=?,
                        category_code=?, note=?, updated_at=?
                    WHERE id COLLATE NOCASE = ? AND deleted_at IS NULL RETURNING *
                    """, arguments: args + [id.uuidString])
            } else {
                row = try Row.fetchOne(database, sql: """
                    INSERT INTO food_entries(record_date,name,kcal,portion,category_code,note,updated_at,created_at,id)
                    VALUES (?,?,?,?,?,?,?,?,?) RETURNING *
                    """, arguments: args + [stamp, nextID().uuidString])
            }
            guard let row else { throw Failure.notFound }
            return try Self.decode(row)
        }
    }

    func delete(_ id: UUID) async throws {
        try await queue.write { database in
            let stamp = now()
            try database.execute(sql: """
                UPDATE food_entries SET deleted_at=?, updated_at=? WHERE id COLLATE NOCASE = ? AND deleted_at IS NULL
                """, arguments: [stamp, stamp, id.uuidString])
            guard database.changesCount == 1 else { throw Failure.notFound }
        }
    }

    func entries(on day: Day) async throws -> [FoodEntry] {
        try await queue.read { try entries(on: day, db: $0) }
    }

    func entries(on day: Day, db database: Database) throws -> [FoodEntry] {
        try entries(in: day...day, db: database)
    }

    func entries(in range: ClosedRange<Day>, db database: Database) throws -> [FoodEntry] {
        try Row.fetchAll(database, sql: """
            SELECT * FROM food_entries WHERE record_date BETWEEN ? AND ? AND deleted_at IS NULL
            ORDER BY record_date, created_at DESC, id DESC
            """, arguments: [range.lowerBound.iso, range.upperBound.iso]).map(Self.decode)
    }

    private static func decode(_ row: Row) throws -> FoodEntry {
        guard let id = UUID(uuidString: row["id"]) else { throw Failure.corruptRecord }
        let code: String? = row["category_code"]
        let category = code.flatMap(FoodCategory.init(rawValue:))
        guard code == nil || category != nil else { throw Failure.corruptRecord }
        let values = FoodValues(day: try Day(row["record_date"]), name: row["name"], kcal: row["kcal"],
                                portion: row["portion"], category: category, note: row["note"])
        return FoodEntry(id: id, values: values, createdAt: row["created_at"], updatedAt: row["updated_at"])
    }
}
