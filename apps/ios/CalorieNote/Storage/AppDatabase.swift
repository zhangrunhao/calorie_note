import Foundation
import GRDB

enum AppDatabase {
    private static let opening = NSLock()

    static func open(at url: URL) throws -> DatabaseQueue {
        try opening.withLock {
            let queue: DatabaseQueue
            if try LedgerUpgrade.hasPendingPublication(at: url) {
                queue = try LedgerUpgrade().resume(at: url)
                LedgerUpgrade.cleanInterrupted(at: url)
            } else {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                let live = try DatabaseQueue(path: url.path)
                LedgerUpgrade.cleanInterrupted(at: url)
                switch try live.read(LedgerSchema.state) {
                case .fresh:
                    try Migrations.make().migrate(live)
                    queue = live
                case .current: queue = live
                case .pending: queue = try LedgerUpgrade().run(on: live, at: url)
                }
            }
            // Orphan cleanup is best effort. A missing safety file must not prevent opening the ledger.
            try? queue.write(SafetyCopy(ledger: url).clean)
            return queue
        }
    }
}
