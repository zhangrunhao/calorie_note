import Foundation
import GRDB

enum AppDatabase {
    static func open(at url: URL) throws -> DatabaseQueue {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: url.path)
        try Migrations.make().migrate(queue)
        return queue
    }
}
