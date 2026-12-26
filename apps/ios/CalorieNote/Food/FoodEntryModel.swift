import Foundation
import Observation

@MainActor @Observable
final class FoodEntryModel {
    let templates: TemplateRepository
    private(set) var query = ""
    private(set) var inputVersion = 0
    private(set) var revision = 0
    private(set) var results = ReuseResults(templates: [], history: [])
    var showsTemplates: Bool { FoodDraft.nonBlank(query) == nil || !results.templates.isEmpty }
    let flow: FoodEntryFlow
    var busy: FoodEntryBusy? { flow.busy }
    var isSaving: Bool { busy != nil }
    private(set) var readError: String?
    private(set) var favoriteMessage: String?

    private let session: LedgerSession
    private let search: @MainActor (String) async throws -> ReuseResults
    private let save: @MainActor (FoodDraft) async throws -> FoodEntry
    private let rise: @MainActor (FoodEntry, Day) async throws -> Level?
    @ObservationIgnored private var loadedRevision: Int?
    @ObservationIgnored private var request = 0

    init(session: LedgerSession, templates: TemplateRepository,
         search: @escaping @MainActor (String) async throws -> ReuseResults,
         save: @escaping @MainActor (FoodDraft) async throws -> FoodEntry,
         rise: @escaping @MainActor (FoodEntry, Day) async throws -> Level?) {
        flow = session.currentEntry()
        self.session = session
        self.templates = templates
        self.search = search
        self.save = save
        self.rise = rise
    }

    func setQuery(_ text: String) {
        guard !text.utf8.elementsEqual(query.utf8) else { return }
        resetSearch(to: text)
    }

    private func resetSearch(to text: String) {
        query = text
        inputVersion += 1
        loadedRevision = nil
        results = ReuseResults(templates: [], history: [])
        invalidate()
    }

    func invalidate() {
        revision += 1
        request += 1
        readError = nil
    }

    func reload() async {
        guard loadedRevision != revision, !Task.isCancelled else { return }
        request += 1
        let current = request
        readError = nil
        do {
            let matches: ReuseResults
            if loadedRevision == nil, FoodDraft.nonBlank(query) != nil {
                matches = try await search(query)
            } else {
                let characters = Set(query.filter { !$0.isWhitespace })
                let filtered = try await ReuseQuery.matching(templates.list(), characters: characters)
                matches = results.replacingTemplates(filtered)
            }
            guard current == request, session.entryFlow === flow, !Task.isCancelled else { return }
            loadedRevision = revision
            results = matches
        } catch {
            guard current == request, session.entryFlow === flow, !Task.isCancelled else { return }
            readError = "读取失败，请重新加载。"
        }
    }

    func open(_ source: FoodEntrySource, focus: FoodEntryForm.Focus = .name, searching: Bool) {
        guard !isSaving, flow.form == nil else { return }
        favoriteMessage = nil
        flow.open(source, query: query, focus: focus, searching: searching)
    }

    func add(_ spec: FoodSpec, from group: FoodEntryGroup) {
        guard flow.form == nil else { return }
        let source = FoodEntrySource.quick(group, spec)
        insert(source.draft(query: query, day: flow.day), source: source, target: .quick(group, spec.historyID))
    }

    func submit(_ draft: FoodDraft, formID: UUID) {
        guard let form = flow.form, form.id == formID else { return }
        var snapshot = draft
        snapshot.day = flow.day
        insert(snapshot, source: form.source, target: .submit)
    }

    func dismissFavoriteMessage() { favoriteMessage = nil }

    func addFavorite(_ draft: FoodDraft, formID: UUID) {
        guard flow.form?.id == formID else { return }
        favorite(draft, target: .favorite)
    }

    func promote(_ spec: FoodSpec) {
        guard flow.form == nil else { return }
        favorite(spec.draft(on: flow.day), target: .promote(spec.historyID))
    }

    private func favorite(_ draft: FoodDraft, target: FoodEntryBusy) {
        start(target) {
            let message: String
            do {
                try await FoodSubmission.saveFavorite(draft, to: self.templates)
                message = "已加入常用，未修改饮食记录"
                self.invalidate()
            } catch TemplateRepository.Failure.duplicate {
                message = "该食物已在常用模板中"
            } catch FoodDraft.Invalid.empty {
                message = "请输入名称。"
            } catch FoodDraft.Invalid.energy {
                message = "热量请填写有效的非负整数，或留空。"
            } catch {
                message = "加入常用失败，请重试。"
            }
            if target == .favorite {
                self.favoriteMessage = message
            } else {
                self.flow.notices.showPromotion(message)
            }
        }
    }

    private func start(_ target: FoodEntryBusy, operation: @escaping @MainActor () async -> Void) {
        guard session.entryFlow === flow, !isSaving, session.writes.reserve() else { return }
        flow.busy = target
        favoriteMessage = nil
        Task {
            defer {
                flow.busy = nil
                session.writes.finish()
            }
            await operation()
        }
    }

    private func insert(_ draft: FoodDraft, source: FoodEntrySource, target: FoodEntryBusy) {
        let destination = source.destination(continuous: flow.continuous)
        let version = inputVersion
        let candidates = results
        start(target) { [self] in
            do {
                let entry = try await save(draft)
                session.didWrite(on: entry.values.day)
                let level = try? await rise(entry, session.today)
                if destination == .home {
                    let notice = FoodEntryNotice.success(name: draft.name, source: source, number: nil, level: level)
                    session.completeEntry(flow, notice: notice)
                    return
                }
                flow.notices.succeed(name: draft.name, source: source, level: level)
                if destination != .stay {
                    let reset = destination == .resetSearch && version == inputVersion
                    if reset { resetSearch(to: "") }
                    flow.closeForm(reset: reset)
                }
            } catch {
                flow.notices.fail(draft: draft, source: source, error: error, candidates: candidates)
            }
        }
    }
}
