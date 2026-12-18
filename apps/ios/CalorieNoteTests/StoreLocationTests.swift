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
        for value: String? in [nil, "", "../db"] {
            #expect(throws: Error.self) { try StoreLocation.url(root: root, testID: value) }
        }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
