import Foundation
import GRDB
import SwiftUI
import Testing

@MainActor
struct OpenBackupTests {
    private let source = TestDatabase()
    private let writes = LedgerWrites()
    private let path = "/api/calorienote/v1/backups"
    private let url = URL(string: "http://127.0.0.1:9123/api/calorienote/v1/backups")

    @Test func addressesStayIsolated() {
        let bundled = "https://backup.invalid" + path
        #expect(OpenBackup.endpoint(bundled + "\n", testing: false)?.absoluteString == bundled)
        #expect(OpenBackup.endpoint(bundled, testing: true) == nil)
        #expect(OpenBackup.endpoint(url?.absoluteString, testing: true) == url)
        #expect(OpenBackup.endpoint(url?.absoluteString, testing: false) == nil)
        #expect(OpenBackup.endpoint("http://backup.invalid" + path, testing: true) == nil)
        #expect(OpenBackup.endpoint("https://127.0.0.1" + path, testing: true) == nil)
        let local = "http://localhost:9123" + path
        #expect(OpenBackup.endpoint(local, testing: true)?.absoluteString == local)
        for address in [nil, "", "https://" + path, bundled + "\n" + bundled,
                        "https://user@backup.invalid" + path, "https://backup.invalid:99999" + path] {
            #expect(OpenBackup.endpoint(address, testing: false) == nil)
        }
    }

    @Test func onlyExactBackupPathIsAccepted() {
        for variant in ["/v1/backups", "/api/CalorieNote/v1/backups", "/api/calorienote/v1/%62ackups",
                        path + "/", path + "/other", path + "?key=value", path + "#fragment"] {
            #expect(OpenBackup.endpoint("https://backup.invalid" + variant, testing: false) == nil)
            #expect(OpenBackup.endpoint("http://127.0.0.1:9123" + variant, testing: true) == nil)
        }
    }

    @Test func disabledConsumesOpening() async throws {
        let queue = try source.open()
        let backup = OpenBackup(url: url) { _ in Issue.record("Unexpected upload") }
        for (phase, enabled) in [(ScenePhase.active, false), (.active, true), (.inactive, true), (.active, true),
                                 (.background, true), (.active, false)] {
            await backup.observe(phase, enabled: enabled, queue: queue, writes: writes)?.value
        }
        let missing = OpenBackup(url: nil) { _ in Issue.record("Missing endpoint") }
        await missing.observe(.active, enabled: true, queue: queue, writes: writes)?.value
    }

    @Test func threeOpeningsSendThreeFullSnapshots() async throws {
        let queue = try source.open()
        try await queue.write(BackupFixture.seed)
        let expected = try await BackupCodec.snapshot(queue)
        var requests: [URLRequest] = []
        let backup = OpenBackup(url: url) { requests.append($0) }
        for phase in [ScenePhase.inactive, .active, .active, .inactive, .active,
                      .background, .inactive, .active, .background, .background, .active] {
            await backup.observe(phase, enabled: true, queue: queue, writes: writes)?.value
        }
        // Rebuilding the ledger after restore is not another opening.
        await backup.observe(.active, enabled: true, queue: queue, writes: LedgerWrites())?.value
        #expect(requests.count == 3)
        for request in requests {
            #expect(request.url == url)
            #expect(request.url?.path(percentEncoded: true) == path)
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let decoded = try LedgerBackup.decodeSource(#require(request.httpBody))
            #expect(decoded.version == .version3)
            #expect(decoded.ledger.sameLedger(as: expected))
        }
    }

    @Test func nextOpenDoesNotWaitForFirstSend() async throws {
        let queue = try source.open()
        var calls = 0
        var firstFinished = false
        let backup = OpenBackup(url: url) { _ in
            calls += 1
            if calls == 1 {
                defer { firstFinished = true }
                try await Task.sleep(for: .seconds(5))
            } else {
                #expect(!firstFinished)
            }
        }
        let first = backup.observe(.active, enabled: true, queue: queue, writes: writes)
        defer { first?.cancel() }
        let deadline = ContinuousClock.now + .seconds(2)
        while calls == 0 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(calls == 1)
        backup.observe(.background, enabled: true, queue: queue, writes: writes)
        await backup.observe(.active, enabled: true, queue: queue, writes: writes)?.value
        #expect(calls == 2)
    }

    @Test func offlineEditOnlyAppearsOnNextOpen() async throws {
        let queue = try source.open()
        var attempts: [LedgerBackup] = []
        let backup = OpenBackup(url: url) { request in
            attempts.append(try LedgerBackup.decode(#require(request.httpBody)))
            if attempts.count == 1 { throw URLError(.notConnectedToInternet) }
        }
        await backup.observe(.active, enabled: true, queue: queue, writes: writes)?.value
        var draft = FoodDraft(day: try Day("2026-12-07"))
        draft.name = "测试新增"
        _ = try await FoodRepository(queue: queue).save(draft, id: nil)
        await backup.observe(.active, enabled: true, queue: queue, writes: writes)?.value
        #expect(attempts.map(\.summary.entries) == [0])
        backup.observe(.background, enabled: true, queue: queue, writes: writes)
        await backup.observe(.active, enabled: true, queue: queue, writes: writes)?.value
        #expect(attempts.map(\.summary.entries) == [0, 1])
        #expect(try await BackupCodec.snapshot(queue).sameLedger(as: #require(attempts.last)))
    }

    @Test func unsafeOrFailedReadDoesNotReusePreviousData() async throws {
        let queue = try source.open()
        try await queue.write(BackupFixture.seed)
        var calls = 0
        let backup = OpenBackup(url: url) { _ in calls += 1 }
        func reopen(_ session: LedgerWrites) async {
            backup.observe(.background, enabled: true, queue: queue, writes: session)
            await backup.observe(.active, enabled: true, queue: queue, writes: session)?.value
        }
        await reopen(writes)
        #expect(calls == 1)
        try #require(writes.reserve())
        await reopen(writes)
        writes.finish()
        try await writes.restore { await reopen(writes) }
        await reopen(writes)
        let uncertain = LedgerWrites()
        try? await uncertain.restore { throw RestoreFailure.uncertain }
        await reopen(uncertain)
        try await queue.write { try $0.execute(sql: "DROP TABLE preferences") }
        await reopen(LedgerWrites())
        try queue.close()
        await reopen(LedgerWrites())
        #expect(calls == 1)
    }
}
