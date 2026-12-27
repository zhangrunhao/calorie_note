import Foundation
import GRDB
import SwiftUI

@MainActor
final class OpenBackup {
    private var ready = true
    private let url: URL?
    private let send: @MainActor (URLRequest) async throws -> Void

    init(url: URL?, send: @escaping @MainActor (URLRequest) async throws -> Void) {
        self.url = url
        self.send = send
    }

    convenience init() {
        #if CALORIE_TESTING
        let address = ProcessInfo.processInfo.environment["CALORIE_TEST_BACKUP_URL"]
        let url = Self.endpoint(address, testing: true)
        #else
        let address = Bundle.main.url(forResource: "OpenBackup.local", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let url = Self.endpoint(address, testing: false)
        #endif
        self.init(url: url) { request in
            _ = try await Self.session.data(for: request)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    static func endpoint(_ address: String?, testing: Bool) -> URL? {
        guard let line = address?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: line, encodingInvalidCharacters: false),
              let host = url.host(), !host.isEmpty,
              url.path(percentEncoded: true) == "/api/calorienote/v1/backups",
              url.user() == nil, url.password() == nil, url.query() == nil, url.fragment() == nil,
              (1...65535).contains(url.port ?? 443) else { return nil }
        if testing {
            guard url.scheme == "http", ["127.0.0.1", "[::1]", "localhost"].contains(host) else { return nil }
        } else if url.scheme != "https" {
            return nil
        }
        return url
    }

    private nonisolated static func encode(_ snapshot: LedgerBackup) async throws -> Data {
        try snapshot.encoded()
    }

    @discardableResult
    func observe(_ phase: ScenePhase, enabled: Bool, queue: DatabaseQueue, writes: LedgerWrites) -> Task<Void, Never>? {
        if phase == .background { ready = true }
        guard phase == .active, ready else { return nil }
        ready = false
        guard enabled, let url, writes.canExport else { return nil }
        return Task {
            guard let snapshot = try? await BackupCodec.snapshot(queue), writes.canExport,
                  let data = try? await Self.encode(snapshot) else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = data
            try? await send(request)
        }
    }
}
