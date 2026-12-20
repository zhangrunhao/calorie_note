import Foundation
import Observation

@MainActor @Observable
final class FoodEntryModel {
    let templates: TemplateRepository
    private(set) var query = ""
    private(set) var revision = 0
    private(set) var results = ReuseResults(templates: [], history: [])
    private(set) var isSaving = false
    private(set) var notice: (id: UUID, text: String)?
    private(set) var readError: String?
    private var failure: (draft: FoodDraft, inputVersion: Int)?

    var writeError: String? {
        guard let draft = failure?.draft else { return nil }
        let energy = draft.kcalText.isEmpty ? "热量未填" : "\(draft.kcalText) kcal"
        let item = [FoodDraft.nonBlank(draft.name), FoodDraft.nonBlank(draft.portion), energy]
            .compactMap { $0 }.joined(separator: " · ")
        return "\(draft.day.iso) · \(item) 写入失败，请重试。"
    }

    private let session: LedgerSession
    private let search: @MainActor (String) async throws -> ReuseResults
    private let save: @MainActor (FoodDraft) async throws -> FoodEntry
    private let rise: @MainActor (FoodEntry, Day) async throws -> Level?
    @ObservationIgnored private var inputVersion = 0
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var pending = [Write]()

    private struct Write {
        let draft: FoodDraft
        let inputVersion: Int
        let form: CheckedContinuation<Day?, Error>?
    }

    init(session: LedgerSession, templates: TemplateRepository,
         search: @escaping @MainActor (String) async throws -> ReuseResults,
         save: @escaping @MainActor (FoodDraft) async throws -> FoodEntry,
         rise: @escaping @MainActor (FoodEntry, Day) async throws -> Level?) {
        self.session = session
        self.templates = templates
        self.search = search
        self.save = save
        self.rise = rise
    }

    func setQuery(_ text: String) {
        guard text != query else { return }
        query = text
        inputVersion += 1
        results = ReuseResults(templates: [], history: [])
        invalidate()
    }

    func invalidate() {
        revision += 1
        request += 1
        readError = nil
    }

    func reload() async {
        request += 1
        let current = request
        readError = nil
        do {
            let matches = try await search(query)
            guard current == request, !Task.isCancelled else { return }
            results = matches
        } catch {
            guard current == request, !Task.isCancelled else { return }
            readError = "读取失败，请重新加载。"
        }
    }

    func dismissNotice(id: UUID) {
        if notice?.id == id { notice = nil }
    }

    func dismissWriteError() {
        failure = nil
    }

    func enqueue(_ draft: FoodDraft) {
        dismissWriteError()
        schedule(draft, form: nil)
    }

    func formSubmission() -> FoodSubmission {
        FoodSubmission { change in
            struct UnsupportedChange: Error {}
            guard case .save(let draft, id: nil) = change else { throw UnsupportedChange() }
            return try await withCheckedThrowingContinuation { form in
                self.schedule(draft, form: form)
            }
        }
    }

    private func schedule(_ draft: FoodDraft, form: CheckedContinuation<Day?, Error>?) {
        // FoodForm already reserved its submission. Every quick tap needs its own slot,
        // including those still waiting behind the first insert and grade calculation.
        guard form != nil || session.writes.reserve() else { return }
        pending.append(Write(draft: draft, inputVersion: inputVersion, form: form))
        guard !isSaving else { return }
        isSaving = true
        Task {
            while !pending.isEmpty {
                let write = pending.removeFirst()
                await perform(write)
                if write.form == nil { session.writes.finish() }
            }
            isSaving = false
        }
    }

    private func perform(_ write: Write) async {
        do {
            let entry = try await save(write.draft)
            if write.form != nil { dismissWriteError() }
            // Only the last queued tap can clear a shared search, and only if none failed.
            if write.inputVersion == inputVersion && pending.isEmpty &&
                failure?.inputVersion != inputVersion && !query.isEmpty {
                setQuery("")
            } else {
                invalidate()
            }
            if write.form == nil { session.didWrite(on: nil) }

            // Read this insert's grade before allowing the next insert to change the total.
            let level = try? await rise(entry, session.today)
            var text = "已添加"
            if let name = entry.values.name {
                text += " · \(name)"
            } else if let kcal = entry.values.kcal {
                text += " · \(kcal) kcal"
            }
            if level == .yellow { text += " · 轻微偏航" }
            if level == .red { text += " · 特殊场景" }
            if failure == nil { notice = (UUID(), text) }
            write.form?.resume(returning: entry.values.day)
        } catch {
            if let form = write.form {
                form.resume(throwing: error)
            } else {
                notice = nil
                failure = (write.draft, write.inputVersion)
            }
        }
    }
}
