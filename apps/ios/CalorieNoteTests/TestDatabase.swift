import Foundation
import GRDB

final class TestDatabase {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var url: URL { root.appending(path: "ledger.sqlite") }

    func open() throws -> DatabaseQueue { try AppDatabase.open(at: url) }

    deinit { try? FileManager.default.removeItem(at: root) }
}
