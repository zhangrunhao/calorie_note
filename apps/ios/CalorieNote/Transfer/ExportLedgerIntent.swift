import AppIntents
import Foundation
import UniformTypeIdentifiers

struct ExportLedgerIntent: AppIntent {
    static let title: LocalizedStringResource = "导出完整备份"
    static let openAppWhenRun = false

    struct Failure: LocalizedError {
        var errorDescription: String? { "无法导出完整备份，请稍后重试。" }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let url = try? StoreLocation.url(
            root: .applicationSupportDirectory,
            testID: ProcessInfo.processInfo.environment["CALORIE_TEST_ID"]
        ) else { throw Failure() }
        return .result(value: try await Self.attachment(using: .shared, at: url))
    }

    @MainActor
    static func attachment(using access: ShortcutExport, at url: URL) async throws -> IntentFile {
        do {
            return try await access.file(at: url) { file in
                IntentFile(data: file.data, filename: file.filename, type: .json)
            }
        } catch {
            throw Failure()
        }
    }
}
