import SwiftUI
import UniformTypeIdentifiers

enum Screen: Equatable {
    case all, attention, terminal, usage, assistant(Assistant)
    var title: String {
        switch self {
        case .all: tr("전체 작업", "All tasks")
        case .attention: tr("확인 필요", "Needs attention")
        case .terminal: tr("터미널", "Terminal")
        case .usage: tr("사용량", "Usage")
        case .assistant(let a): a.rawValue
        }
    }
}

@Observable @MainActor final class Dashboard {
    let sample: Bool
    init(sample: Bool = false) {
        self.sample = sample
        if sample {
            workspace = Workspace(folder: "Studio", observing: true)
            records = Self.sampleJobs
            inspections["Studio"] = Inspection(limits: [Limit(assistant: .codex, minutes: 300, remaining: 78)])
            gemini = [Limit(assistant: .gemini, minutes: 10080, remaining: 62)]
        }
    }

    private var store: Store?
    private(set) var workspace = Workspace()
    private(set) var general: String?
    private(set) var records = [Job]()
    private(set) var lastCheck: Inspection?
    private var inspections: [String: Inspection] = [:]
    private var drafts: [String: Draft] = [:]
    private(set) var draftPath: String?
    private(set) var gemini = [Limit]()
    private(set) var checking = false
    private(set) var historyErrors = Set<String>()
    private(set) var scanning = false
    private(set) var permission: Permission?
    private(set) var active: String?
    private var live: Codex?
    private var prepared: Codex?
    private var watcher: Task<([Job], Set<String>), Error>?
    private var revision = 0

    var screen = Screen.all
    var search = ""
    var selected: String?
    var composing = false
    var managing = false
    var draft = Draft()
    var draftError: String?
    var notice: String?
    var jobs: [Job] { workspace.visible(records) }
    var activeProject: String? { records.first { $0.id == active }?.project }
    var historyError: Bool {
        workspace.folder.map(historyErrors.contains) ?? !historyErrors.isEmpty
    }
    var canChange: Bool { !sample && storageReady && !composing }
    var contextPath: String? { composing ? draftPath : workspace.folder ?? general }
    var inspection: Inspection? { contextPath.flatMap { inspections[$0] } }
    var canCompose: Bool { !sample && storageReady && active == nil && !composing && !managing }
    var availableProjects: [Project] { workspace.projects.filter { $0.path != general } }
    var projectName: String {
        contextPath.map(projectLabel) ?? tr("모든 프로젝트", "All projects")
    }

    func projectLabel(_ path: String) -> String {
        if path == general { return tr("일반", "General") }
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        let matches = availableProjects.filter { $0.name == name }
        if matches.count > 1 || name == tr("일반", "General") {
            let parent = url.deletingLastPathComponent().lastPathComponent
            let sameParent = matches.filter { URL(fileURLWithPath: $0.path).deletingLastPathComponent().lastPathComponent == parent }
            return sameParent.count > 1 ? path : parent + " / " + name
        }
        return name
    }

    func readable(_ path: String) -> Bool {
        let folder = URL(fileURLWithPath: path)
        return folder.resolvingSymlinksInPath().path == path &&
            FileManager.default.isReadableFile(atPath: path) &&
            (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    var example: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Examples")
    }

    func openStorage(at dir: URL) async {
        guard !sample, store == nil else { return }
        do {
            let db = try await Task.detached(priority: .userInitiated) { try Store(directory: dir) }.value
            var stored = try db.workspace()
            let local = dir.deletingLastPathComponent().appendingPathComponent("General")
            try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            guard readable(local.path) else { throw DashboardError.storage }
            general = local.path
            stored.add(local.path, observing: false)
            try db.save(stored)
            workspace = stored
            store = db
            try purge()
            try db.transaction {
                for var job in try db.jobs() where job.resumable && job.stage.active {
                    job.stage = .uncertain
                    try db.save(job)
                }
            }
            try load()
        } catch { storageError() }
    }

    var storageReady: Bool { store != nil }
    var filtered: [Job] {
        jobs.filter { job in
            switch screen {
            case .attention: if !job.displayedStage.needsAttention { return false }
            case .terminal: if !job.external { return false }
            case .assistant(let a): if job.assistant != a { return false }
            default: break
            }
            return search.isEmpty || [projectLabel(job.project), job.title, job.assistant.id, job.model ?? "", job.displayedStage.label,
                                     job.attachment ?? "", job.result ?? ""].contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }
    var current: Job? { filtered.first { $0.id == selected } ?? filtered.first }

    func navigate(_ page: Screen) {
        screen = page
        selected = nil
        search = ""
    }

    private func storageError() {
        notice = tr("저장소를 열 수 없어요. 프로젝트 안에서 앱을 실행해 주세요.",
                    "Storage unavailable. Run the app from its project folder.")
    }

    private func load() throws {
        guard let store else { throw DashboardError.storage }
        let paths = Set(workspace.projects.map(\.path))
        records = try store.jobs().filter { paths.contains($0.project) }
    }

    private func purge() throws {
        guard let store else { throw DashboardError.storage }
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        for job in try store.jobs() where job.external && job.updated < cutoff { try store.remove(job.id) }
    }

    func chooseFolder() {
        guard canChange else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.prompt = tr("추가", "Add")
        panel.message = tr("선택한 폴더의 Claude Code 작업을 관찰합니다. 대화 본문은 저장하지 않습니다.",
                           "Observe Claude Code sessions in these folders. Chat text is excluded.")
        if panel.runModal() == .OK { connect(panel.urls) }
    }

    func connect(_ urls: [URL]) {
        guard canChange else { return }
        let folders = urls.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        guard let first = folders.first, folders.allSatisfy(readable) else {
            notice = tr("폴더를 열 수 없어요.", "Folder unavailable.")
            return
        }
        var next = workspace
        for path in folders { next.add(path, observing: path != general) }
        next.select(first)
        if commit(next) {
            managing = false
            navigate(.all)
            Task { await scan() }
        }
    }

    func chooseProject(_ path: String?) {
        guard canChange else { return }
        var next = workspace
        next.select(path)
        do {
            try store?.save(next)
            workspace = next
            navigate(.all)
        } catch { storageError() }
    }

    func disconnect(_ path: String) {
        guard canChange, path != general, path != activeProject else { return }
        var next = workspace
        next.disconnect(path)
        if commit(next) {
            drafts[path] = nil
            inspections[path] = nil
            if draftPath == path { draft = Draft(); draftPath = nil }
            selected = nil
        }
    }

    func observe(_ enabled: Bool, path: String, erase: Bool = false) {
        guard workspace.includes(path), path != general else { return }
        var next = workspace
        next.setObservation(enabled, in: path, clear: erase)
        if commit(next, erase: erase ? path : nil), enabled { Task { await scan() } }
    }

    @discardableResult private func commit(_ next: Workspace, erase: String? = nil) -> Bool {
        guard let store else { return false }
        watcher?.cancel()
        revision += 1
        do {
            try store.transaction {
                if let erase {
                    for job in records where job.external && job.project == erase { try store.remove(job.id) }
                }
                try store.save(next)
            }
            workspace = next
            historyErrors.formIntersection(next.projects.filter(\.observing).map(\.path))
            try load()
            return true
        } catch { storageError(); return false }
    }

    func scan() async {
        guard !scanning, let store else { return }
        scanning = true
        defer { scanning = false }
        do {
            if records.contains(where: { $0.external && $0.updated.timeIntervalSinceNow < -30 * 86400 }) {
                try purge()
                try load()
            }
            let observed = workspace.projects.filter(\.observing)
            guard !observed.isEmpty else { return }
            let start = revision
            let previous = Dictionary(grouping: records.filter(\.external), by: \.project)
            let task = Task.detached(priority: .utility) {
                let history = ClaudeHistory()
                var changes = [Job]()
                var failed = Set<String>()
                for item in observed {
                    try Task.checkCancellation()
                    let scope = Workspace(folder: item.path, observing: true, since: item.since)
                    do {
                        let rows = try history.changes(in: scope, previous: previous[item.path] ?? []) {
                            failed.insert(item.path)
                        }
                        changes.append(contentsOf: rows)
                    } catch {
                        try Task.checkCancellation()
                        failed.insert(item.path)
                    }
                }
                return (changes, failed)
            }
            watcher = task
            let (updates, failed) = try await task.value
            guard start == revision else { return }
            historyErrors = failed
            if !updates.isEmpty {
                try store.transaction { for job in updates { try store.save(job) } }
                try load()
            }
        } catch is CancellationError {
        } catch { storageError() }
    }

    // Query just the current context. Adding folders never fans out into provider sessions.
    func refresh() async {
        guard !sample, !checking, prepared == nil, let path = contextPath, let store else { return }
        checking = true
        defer { checking = false }
        let folder = URL(fileURLWithPath: path)
        let quota = Task.detached(priority: .utility) { (try? Limit.gemini(folder: folder)) ?? [] }
        await scan()
        var snapshot = Inspection()
        do {
            let client = try Codex(folder: folder)
            defer { client.close() }
            snapshot = try await client.inspect()
        } catch { snapshot = Inspection() }
        inspections[path] = snapshot
        lastCheck = snapshot
        gemini = await quota.value
        workspace.lookups += 1
        do { try store.save(workspace) } catch { storageError() }
        for job in records where job.resumable && job.id != active && readable(job.project) {
            guard let client = try? Codex(folder: URL(fileURLWithPath: job.project)) else { continue }
            defer { client.close() }
            if let restored = try? await client.recover(job), restored != job, workspace.includes(job.project) {
                do { try store.save(restored); try load() } catch { storageError() }
            }
        }
    }

    func compose() {
        guard canCompose, let path = workspace.folder ?? general else { return }
        chooseDraft(path)
        if case .assistant(let assistant) = screen, assistant.manual, draft.request.isEmpty {
            draft.assistant = assistant
        }
        composing = true
        if inspection == nil || (inspection?.checked.timeIntervalSinceNow ?? 0) < -120 {
            Task { await refresh() }
        }
    }

    func chooseDraft(_ path: String) {
        guard workspace.includes(path), active == nil else { return }
        discardReview()
        if let old = draftPath { drafts[old] = draft }
        draftPath = path
        draft = drafts.removeValue(forKey: path) ?? Draft()
        draftError = readable(path) ? nil : tr("폴더에 접근할 수 없어요.", "Folder unavailable.")
    }

    func review() async {
        guard !checking, let path = draftPath, workspace.includes(path), active == nil,
              prepared == nil, draft.valid, draft.assistant == .codex else { return }
        guard readable(path) else {
            draftError = tr("폴더를 열 수 없어요.", "Folder unavailable.")
            return
        }
        draftError = nil
        checking = true
        defer { checking = false }
        do {
            let client = try Codex(folder: URL(fileURLWithPath: path))
            prepared = client
            let snapshot = try await client.prepare()
            guard prepared === client, draftPath == path else { return }
            inspections[path] = snapshot
            lastCheck = snapshot
        } catch {
            discardReview()
            draftError = tr("전송 보류 · 로그인과 모델, 남은 한도를 확인해 주세요.",
                            "On hold. Check your sign-in, model and quota.")
        }
    }

    func discardReview() {
        prepared?.close()
        prepared = nil
        if let draftPath { inspections[draftPath]?.profile = nil }
    }

    func attach(example: Bool = false) {
        guard let path = draftPath else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: path)
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText]
        let url = example ? self.example.appendingPathComponent("meeting.md") : panel.runModal() == .OK ? panel.url : nil
        guard let url else { return }
        do {
            draft.attachment = try Attachment(url, in: path)
            if example && draft.request.isEmpty {
                draft.request = tr("다음 회의까지 끝낼 일만 정리해 줘", "List only tasks due by the next meeting.")
            }
            draftError = nil
        } catch {
            draftError = tr("프로젝트 안의 64KB 이하 UTF-8 문서(.md, .txt)를 골라 주세요.",
                            "Choose a UTF-8 .md or .txt file up to 64 KB in this project.")
        }
    }

    var canSubmit: Bool {
        if active != nil || !draft.valid || store == nil || !composing || draftPath == nil { return false }
        if draft.assistant.manual { return true }
        return draft.assistant == .codex && !checking && inspection?.profile != nil && inspection?.exhausted == false
    }

    func send() async {
        guard canSubmit, let path = draftPath, workspace.includes(path), let store else { return }
        guard readable(path) else {
            draftError = tr("폴더를 열 수 없어요.", "Folder unavailable.")
            discardReview()
            return
        }
        let draft = self.draft
        var job = Job(project: path, assistant: draft.assistant, stage: .sending,
                      request: draft.request, attachment: draft.attachment?.name)
        do {
            if draft.assistant.manual {
                job.stage = .prepared
                job.request = draft.payload
                try store.insert(job)
                try reveal(job)
                return
            }
            guard let profile = inspection?.profile, let client = prepared else { return }
            prepared = nil
            active = job.id
            defer { live?.close(); live = nil; active = nil; permission = nil }
            live = client
            try await client.submit(job, text: draft.payload, expected: profile) { next, approval in
                var record = next
                record.updated = Date()
                if record.stage == .sending {
                    try store.transaction {
                        try store.insert(record)
                        workspace.submissions += 1
                        try store.save(workspace)
                    }
                    try reveal(record)
                } else {
                    try store.save(record)
                    permission = approval
                    try load()
                }
            }
        } catch {
            if var saved = records.first(where: { $0.id == job.id }) {
                saved.stage = .uncertain
                update(saved)
            } else {
                draftError = tr("전송 보류 · 연결과 설정을 다시 확인해 주세요.", "On hold. Check the connection and settings.")
                inspections[path] = nil
            }
        }
    }

    private func reveal(_ job: Job) throws {
        try load()
        if workspace.folder != nil && workspace.folder != job.project {
            workspace.select(job.project)
            try store?.save(workspace)
        }
        navigate(.all)
        selected = job.id
        composing = false
        discardReview()
        drafts[job.project] = nil
        draftPath = nil
        draft = Draft()
    }

    func update(_ job: Job) {
        guard !sample else { return }
        do { try store?.save(job); try load() } catch { storageError() }
    }

    func remove(_ job: Job) {
        guard !job.external, !job.resumable, job.id != active else { return }
        do { try store?.remove(job.id); try load() } catch { storageError() }
    }

    func control(approve: Bool? = nil) {
        guard let live, var job = records.first(where: { $0.id == active }) else { return }
        do {
            if let approve {
                try live.respond(allow: approve)
                job.stage = live.permission == nil ? .running : .approval
            } else {
                try live.stop()
                job.stage = .stopping
            }
            permission = live.permission
            update(job)
        } catch { notice = tr("응답을 확인할 수 없어요.", "No confirmation received.") }
    }
}
