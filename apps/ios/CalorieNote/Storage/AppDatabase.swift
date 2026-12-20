import Foundation
import GRDB

enum AppDatabase {
    static func open(at url: URL) throws -> DatabaseQueue {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: url.path)
        try Migrations.make().migrate(queue)
        // Orphan cleanup is best effort. A missing safety file must not prevent opening the ledger.
        try? queue.write(SafetyCopy(ledger: url).clean)
        return queue
    }
}
