import Foundation
import Testing

struct StoreLocationTests {
    @Test func testStoreNeverFallsBack() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let run = UUID().uuidString
        let first = try StoreLocation.url(root: root, testID: run)
        let other = try StoreLocation.url(root: root, testID: UUID().uuidString)
        #expect(first != other && first != root.appending(path: "ledger.sqlite"))
        #expect(first == root.appending(path: "UITests/\(run)/ledger.sqlite"))
        #expect(try StoreLocation.url(root: root, testID: run) == first)
        let safety = StoreLocation.safetyDirectory(for: first)
        #expect(safety == root.appending(path: "UITests/\(run)/Safety", directoryHint: .isDirectory))
        #expect(safety != StoreLocation.safetyDirectory(for: other))
        #expect(safety != StoreLocation.safetyDirectory(for: root.appending(path: "ledger.sqlite")))
        let upgrade = StoreLocation.upgradeDirectory(for: first)
        #expect(upgrade == root.appending(path: "UITests/\(run)/Upgrade/ledger.sqlite", directoryHint: .isDirectory))
        #expect(upgrade != safety)
        #expect(upgrade != StoreLocation.upgradeDirectory(for: other))
        #expect(upgrade != StoreLocation.upgradeDirectory(for: root.appending(path: "ledger.sqlite")))
        for value: String? in [nil, "", "../db"] {
            #expect(throws: Error.self) { try StoreLocation.url(root: root, testID: value) }
        }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
