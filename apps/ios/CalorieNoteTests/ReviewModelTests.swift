import Foundation
import Testing

@MainActor
struct ReviewModelTests {
    private func statistics() throws -> StatisticsModel {
        let session = LedgerSession(today: try Day("2026-12-18")) { _, _ in throw CancellationError() }
        return StatisticsModel(session: session, read: { _, _ in [] }, write: { _, _, _ in })
    }

    private func file(_ text: String) -> ReviewFile {
        ReviewFile(filename: "review.json", data: Data(text.utf8), dayCount: 1, weekCount: 1,
                   monthCount: 1, foodCount: 0, weightCount: 0, average: nil, includedDays: 0)
    }

    @Test func previewStaysCurrent() async throws {
        let stats = try statistics()
        stats.session.select(try Day("2026-10-02"))
        var reads = 0
        let model = ReviewModel(statistics: stats) { _, _ in
            reads += 1
            return file(String(reads))
        }
        #expect(model.start.iso == "2026-12-07" && model.end.iso == "2026-12-13")
        await model.prepare()
        let initial = try #require(model.file)
        #expect(model.confirmPreview())
        await model.prepare()
        let saved = try #require(model.beginExport())
        #expect(saved.data == initial.data && reads == 1)
        #expect(model.beginExport() == nil)
        model.finish(.cancelled)
        #expect(model.message == nil && !model.exporting)
        stats.session.didWrite(on: nil)
        #expect(model.file == nil && model.beginExport() == nil)
        await model.prepare()
        #expect(model.needsReview && model.beginExport() == nil)
        #expect(model.confirmPreview())
        #expect(model.beginExport()?.data == Data("2".utf8))
        model.finish(.failed)
        #expect(model.message != nil && model.end.iso == "2026-12-13")
        stats.session.refreshToday(try Date("2026-12-21T05:00:00Z", strategy: .iso8601), zone: .gmt)
        #expect(model.needsReview && model.start.iso == "2026-12-07")
        model.previousWeek()
        #expect(model.start.iso == "2026-12-14" && model.end.iso == "2026-12-20")
    }

    @Test func invalidDatesAndRetry() async throws {
        let stats = try statistics()
        var reads = 0
        let model = ReviewModel(statistics: stats, range: try Day("2026-01-01")...Day("2026-01-31")) { _, _ in
            reads += 1
            guard reads > 1 else { throw CocoaError(.fileWriteUnknown) }
            return file("once")
        }
        #expect(model.start.iso == "2026-01-01" && model.end.iso == "2026-01-31")
        model.start = stats.session.today
        await model.prepare()
        #expect(reads == 0 && model.invalidRange && model.beginExport() == nil)
        model.end = model.start
        await model.prepare()
        #expect(model.loadFailed && model.file == nil && !model.busy)
        await model.prepare()
        #expect(!model.loadFailed && model.beginExport()?.data == Data("once".utf8))
        model.finish(.saved)
        #expect(!model.exporting && model.message == "复盘文件已保存。")
        #expect(model.beginExport() != nil && model.refreshKey == nil)
        stats.session.didWrite(on: nil)
        model.finish(.cancelled)
        #expect(model.refreshKey == model.input && model.file == nil && model.message == nil)
        await model.prepare()
        #expect(reads == 3 && model.file != nil)
    }

    @Test(.timeLimit(.minutes(1))) func obsoletePreview() async throws {
        typealias Reply = CheckedContinuation<ReviewFile, Error>
        let (stream, sender) = AsyncStream<Reply>.makeStream()
        var replies = stream.makeAsyncIterator()
        let stats = try statistics()
        let model = ReviewModel(statistics: stats) { _, _ in
            try await withCheckedThrowingContinuation { sender.yield($0) }
        }
        let first = Task { await model.prepare() }
        let old = try #require(await replies.next())
        let day = model.start
        model.start = model.end
        let second = Task { await model.prepare() }
        let stale = try #require(await replies.next())
        model.start = day
        let third = Task { await model.prepare() }
        let latest = try #require(await replies.next())
        latest.resume(returning: file("latest"))
        await third.value
        stale.resume(throwing: CocoaError(.fileReadUnknown))
        old.resume(returning: file("old"))
        await second.value
        await first.value
        sender.finish()
        #expect(model.file?.data == Data("latest".utf8) && !model.loadFailed)
    }

    @Test(.timeLimit(.minutes(1))) func invalidRangeDuringLoadDoesNotBlockRetry() async throws {
        let (stream, sender) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        var calls = 0
        let model = ReviewModel(statistics: try statistics()) { _, _ in
            calls += 1
            if calls == 1 { await withCheckedContinuation { sender.yield($0) } }
            return file(String(calls))
        }
        let original = model.start
        let first = Task { await model.prepare() }
        let suspended = try #require(await iterator.next())
        model.start = try model.end.adding(days: 1)
        await model.prepare()
        suspended.resume()
        await first.value
        sender.finish()
        model.start = original
        await model.prepare()
        #expect(!model.busy && model.file?.data == Data("2".utf8))
    }

    @Test(.timeLimit(.minutes(1))) func noExportDuringWrite() async throws {
        let (stream, sender) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = stream.makeAsyncIterator()
        let session = try statistics().session
        let stats = StatisticsModel(session: session, read: { _, _ in [] }, write: { _, _, _ in
            await withCheckedContinuation { sender.yield($0) }
        })
        let model = ReviewModel(statistics: stats) { _, _ in file("before") }
        await model.prepare()
        let write = Task { await stats.setMode(.exclude, on: model.start) }
        let waiting = try #require(await iterator.next())
        #expect(model.beginExport() == nil && !model.confirmPreview())
        waiting.resume()
        await write.value
        sender.finish()
        #expect(model.file == nil && model.beginExport() == nil)
    }
}
