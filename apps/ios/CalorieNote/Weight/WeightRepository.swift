import Foundation
import GRDB

struct WeightRepository: Sendable {
    enum Failure: Error { case changed, corrupt }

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

    static func entries(on day: Day, db database: Database) throws -> [WeightEntry] {
        try entries(in: day...day, db: database)
    }

    static func entries(in range: ClosedRange<Day>, db database: Database) throws -> [WeightEntry] {
        try Row.fetchAll(database, sql: """
            SELECT * FROM weight_entries WHERE record_date BETWEEN ? AND ? AND deleted_at IS NULL
            ORDER BY record_date, tag_code
            """, arguments: [range.lowerBound.iso, range.upperBound.iso]).map(decode)
    }

    func save(day: Day, grams: Int64, expected: WeightEntry?) async throws -> WeightEntry {
        guard grams > 0, grams % 10 == 0 else { throw WeightEntry.Invalid() }
        return try await queue.write { database in
            let current = try Self.entries(on: day, db: database).primaryWeight
            guard current == expected else { throw Failure.changed }
            let stamp = now()
            let row: Row?
            if let current {
                row = try Row.fetchOne(database, sql: """
                    UPDATE weight_entries SET weight_g=?, updated_at=?
                    WHERE id COLLATE NOCASE = ? AND record_date=? AND deleted_at IS NULL RETURNING *
                    """, arguments: [grams, stamp, current.id.uuidString, day.iso])
            } else {
                row = try Row.fetchOne(database, sql: """
                    INSERT INTO weight_entries(id,record_date,weight_g,tag_code,created_at,updated_at)
                    VALUES (?,?,?,NULL,?,?) RETURNING *
                    """, arguments: [nextID().uuidString, day.iso, grams, stamp, stamp])
            }
            guard let row else { throw Failure.changed }
            return try Self.decode(row)
        }
    }

    private static func decode(_ row: Row) throws -> WeightEntry {
        let code: String? = row["tag_code"]
        let tag = code.flatMap(WeightTag.init(rawValue:))
        guard let id = UUID(uuidString: row["id"]), code == nil || tag != nil else {
            throw Failure.corrupt
        }
        return WeightEntry(id: id, day: try Day(row["record_date"]), grams: row["weight_g"], tag: tag,
                           createdAt: row["created_at"], updatedAt: row["updated_at"])
    }
}
