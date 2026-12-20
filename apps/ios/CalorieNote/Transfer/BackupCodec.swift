import Foundation
import GRDB

enum BackupCodec {
    static func capture(_ database: Database, createdAt: Int64) throws -> BackupV1 {
        var tables: [BackupTable: [BackupV1.Record]] = [:]
        for table in BackupTable.allCases {
            let filter = table.softDeletes ? " WHERE deleted_at IS NULL" : ""
            let keys = table.fields
            let sql = "SELECT \(columns(keys)) FROM \(table.table)\(filter)"
            let cursor = try Row.fetchCursor(database, sql: sql)
            var records: [BackupV1.Record] = []
            while let row = try cursor.next() {
                var record: BackupV1.Record = [:]
                for (index, key) in keys.enumerated() {
                    let value: DatabaseValue = row[index]
                    switch value.storage {
                    case .null: record[key] = .null
                    case .int64(let number): record[key] = .integer(number)
                    case .string(let text): record[key] = .text(text)
                    default: throw BackupV1.Invalid()
                    }
                }
                records.append(record)
            }
            tables[table] = records
        }
        return try BackupV1(createdAt: createdAt, tables: tables)
    }

    static func clear(_ database: Database) throws {
        for table in BackupTable.allCases { try database.execute(sql: "DELETE FROM \(table.table)") }
    }

    static func insert(_ file: BackupV1, into database: Database) throws {
        for table in BackupTable.allCases {
            let keys = table.fields
            let placeholders = Array(repeating: "?", count: keys.count).joined(separator: ",")
            let sql = "INSERT INTO \(table.table) (\(columns(keys))) VALUES (\(placeholders))"
            let statement = try database.makeStatement(sql: sql)
            for row in file.tables[table, default: []] {
                let values: [DatabaseValue] = try keys.map { key in
                    switch row[key] {
                    case .text(let text): text.databaseValue
                    case .integer(let number): number.databaseValue
                    case .null: DatabaseValue.null
                    case nil: throw BackupV1.Invalid()
                    }
                }
                try statement.execute(arguments: StatementArguments(values))
            }
        }
    }

    // Only static keys from BackupTable can reach the SQL. All data uses bound parameters.
    private static func columns(_ fields: [String]) -> String {
        fields.map { key in
            key.map { $0.isUppercase ? "_" + $0.lowercased() : String($0) }.joined()
        }.joined(separator: ",")
    }
}
