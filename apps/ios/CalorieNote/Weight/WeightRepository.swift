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

    static func defaultTag(db database: Database) throws -> WeightTag {
        guard let code = try String.fetchOne(database, sql: "SELECT default_weight_tag FROM preferences WHERE id=1"),
              let tag = WeightTag(rawValue: code) else { throw Failure.corrupt }
        return tag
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

    func save(day: Day, grams: Int64, tag: WeightTag,
              replacing expected: WeightEntry? = nil) async throws -> WeightSave {
        guard grams > 0, grams % 10 == 0 else { throw WeightEntry.Invalid() }
        return try await queue.write { database in
            let current = try Self.entries(on: day, db: database).first { $0.tag == tag }
            let row: Row?
            if let current {
                // A confirmation is valid only for the exact record the user was shown.
                guard expected == current else { return .confirm(current) }
                row = try Row.fetchOne(database, sql: """
                    UPDATE weight_entries SET weight_g=?,updated_at=?
                    WHERE record_date=? AND tag_code=? AND deleted_at IS NULL RETURNING *
                    """, arguments: [grams, now(), day.iso, tag.rawValue])
            } else {
                guard expected == nil else { throw Failure.changed }
                let stamp = now()
                row = try Row.fetchOne(database, sql: """
                    INSERT INTO weight_entries(id,record_date,weight_g,tag_code,created_at,updated_at)
                    VALUES (?,?,?,?,?,?) RETURNING *
                    """, arguments: [nextID().uuidString, day.iso, grams, tag.rawValue, stamp, stamp])
            }
            guard let row else { throw Failure.changed }
            return .saved(try Self.decode(row))
        }
    }

    private static func decode(_ row: Row) throws -> WeightEntry {
        guard let id = UUID(uuidString: row["id"]), let tag = WeightTag(rawValue: row["tag_code"]) else {
            throw Failure.corrupt
        }
        return WeightEntry(id: id, day: try Day(row["record_date"]), grams: row["weight_g"], tag: tag,
                           createdAt: row["created_at"], updatedAt: row["updated_at"])
    }
}
