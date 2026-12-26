import Foundation

enum StoreLocation {
    static func safetyDirectory(for ledger: URL) -> URL {
        ledger.deletingLastPathComponent().appending(path: "Safety", directoryHint: .isDirectory)
    }

    static func upgradeDirectory(for ledger: URL) -> URL {
        ledger.deletingLastPathComponent().appending(path: "Upgrade", directoryHint: .isDirectory)
            .appending(component: ledger.lastPathComponent, directoryHint: .isDirectory)
    }

    static func url(root: URL, testID: String?) throws -> URL {
        #if CALORIE_TESTING
        guard let testID, let run = UUID(uuidString: testID) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return root.appending(path: "UITests/\(run.uuidString)/ledger.sqlite")
        #else
        return root.appending(path: "ledger.sqlite")
        #endif
    }
}
