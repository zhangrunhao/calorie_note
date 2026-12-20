import Foundation
import GRDB
import Observation

struct BackupSummary: Equatable, Sendable {
    let range: ClosedRange<String>?
    let entries: Int
    let templates: Int
    let weights: Int
    let details: Int
    let rules: Int
    var isEmpty: Bool { range == nil && templates == 0 && rules == 0 }
}

extension LedgerBackup {
    var summary: BackupSummary {
        func count(_ table: BackupTable) -> Int { tables[table, default: []].count }
        var range: ClosedRange<String>?
        for table in [BackupTable.entries, .weights, .details] {
            for row in tables[table, default: []] {
                guard case .text(let date) = row["recordDate"] else { continue }
                range = min(range?.lowerBound ?? date, date)...max(range?.upperBound ?? date, date)
            }
        }
        return BackupSummary(range: range, entries: count(.entries), templates: count(.templates),
                             weights: count(.weights), details: count(.details), rules: count(.rules))
    }
}

extension BackupCodec {
    static func snapshot(_ queue: DatabaseQueue) async throws -> LedgerBackup {
        try await queue.read { try capture($0, createdAt: Int64(Date.now.timeIntervalSince1970 * 1_000)) }
    }
}

struct BackupFile: Sendable {
    let data: Data
    let filename: String

    init(_ backup: LedgerBackup) async throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let date = Date(timeIntervalSince1970: Double(backup.createdAt) / 1_000)
        filename = "calorie-note-backup_\(formatter.string(from: date)).json"
        data = try backup.encoded()
    }
}

@MainActor @Observable
final class BackupModel {
    enum Outcome { case saved, cancelled, failed }
    private let capture: () async throws -> LedgerBackup
    private let writes: LedgerWrites
    var canExport: Bool { !busy && writes.canExport }
    private var snapshot: LedgerBackup?
    private(set) var summary: BackupSummary?
    private(set) var message: String?
    private(set) var busy = false

    init(writes: LedgerWrites = LedgerWrites(), capture: @escaping () async throws -> LedgerBackup) {
        self.writes = writes
        self.capture = capture
    }

    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        _ = await refresh()
    }

    private func refresh() async -> LedgerBackup? {
        message = nil
        do {
            let current = try await capture()
            snapshot = current
            summary = current.summary
            return current
        } catch {
            snapshot = nil
            summary = nil
            message = "读取备份内容失败，请重试。"
            return nil
        }
    }

    func beginExport() async -> BackupFile? {
        guard canExport, let previous = snapshot else { return nil }
        let revision = writes.revision
        busy = true
        guard let current = await refresh() else { busy = false; return nil }
        guard current.sameLedger(as: previous) else {
            message = "账本已变化，请重新核对后再导出。"
            busy = false
            return nil
        }
        do {
            let file = try await BackupFile(current)
            guard writes.canExport else { finish(.cancelled); return nil }
            // A write can start and finish while the read or JSON encoding is suspended.
            guard revision == writes.revision else {
                if await refresh() != nil { message = "账本已变化，请重新核对后再导出。" }
                busy = false
                return nil
            }
            return file
        } catch {
            finish(.failed)
            return nil
        }
    }

    func finish(_ outcome: Outcome) {
        busy = false
        switch outcome {
        case .saved: message = "完整备份已保存。"
        case .failed: message = "保存失败，请检查可用空间和保存位置后重试。"
        case .cancelled: message = nil
        }
    }
}
