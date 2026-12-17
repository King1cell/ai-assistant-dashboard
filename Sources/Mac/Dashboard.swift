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
            jobs = Self.sampleJobs
            inspection = Inspection(limits: [Limit(assistant: .codex, minutes: 300, remaining: 78)])
            gemini = [Limit(assistant: .gemini, minutes: 10080, remaining: 62)]
        }
    }

    private var store: Store?
    private(set) var workspace = Workspace()
    private(set) var jobs = [Job]()
    private(set) var inspection: Inspection?
    private(set) var gemini = [Limit]()
    private(set) var checking = false
    private(set) var historyError = false
    private(set) var scanning = false
    private(set) var permission: Permission?
    private(set) var active: String?
    private var live: Codex?
    private var prepared: Codex?
    private var watcher: Task<([Job], Bool), Error>?
    private var revision = 0

    var screen = Screen.all
    var search = ""
    var selected: String?
    var composing = false
    var managing = false
    var draft = Draft()
    var draftError: String?
    var notice: String?
    var projectName: String { workspace.folder.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "" }
    var canChange: Bool { active == nil && !checking }
    var example: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Examples")
    }

    func openStorage(at dir: URL) async {
        guard !sample, store == nil else { return }
        do {
            let db = try await Task.detached(priority: .userInitiated) { try Store(directory: dir) }.value
            workspace = try db.workspace()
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
            return search.isEmpty || [job.title, job.assistant.id, job.model ?? "", job.displayedStage.label,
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
        jobs = try store.jobs().filter { $0.project == workspace.folder }
    }

    private func purge() throws {
        guard let store else { throw DashboardError.storage }
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        for job in try store.jobs() where job.external && job.updated < cutoff { try store.remove(job.id) }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.message = tr("이 폴더의 Claude Code 작업 기록을 읽습니다. 대화 내용은 저장하지 않습니다.",
                           "Read Claude Code activity for this folder. Conversation text stays out of the dashboard.")
        if panel.runModal() == .OK, let url = panel.url { connect(url) }
    }

    func connect(_ folder: URL) {
        guard let store, canChange else { return }
        let location = folder.resolvingSymlinksInPath().standardizedFileURL.path
        if location != workspace.folder { draft = Draft() }
        watcher?.cancel()
        revision += 1
        do {
            workspace.folder = location
            workspace.observing = true
            try store.save(workspace)
            try load()
            navigate(.all)
            managing = false
            historyError = false
            inspection = nil
            gemini = []
            Task { await refresh() }
        } catch { storageError() }
    }

    func observe(_ enabled: Bool, erase: Bool = false) {
        guard let store else { return }
        watcher?.cancel()
        revision += 1
        workspace.observing = enabled
        historyError = false
        do {
            try store.transaction {
                if erase {
                    workspace.since = Date()
                    for job in try store.jobs() where job.external { try store.remove(job.id) }
                }
                try store.save(workspace)
            }
            try load()
            if enabled { Task { await scan() } }
        } catch { storageError() }
    }

    func scan() async {
        guard !scanning, let store else { return }
        scanning = true
        defer { scanning = false }
        do {
            if jobs.contains(where: { $0.external && $0.updated < ClaudeHistory.cutoff(workspace) }) {
                try purge()
                try load()
            }
            guard workspace.observing, workspace.folder != nil else { return }
            let start = revision
            let last = jobs.filter(\.external)
            let task = Task.detached(priority: .utility) { [workspace] in
                var failed = false
                let changes = try ClaudeHistory().changes(in: workspace, previous: last) { failed = true }
                return (changes, failed)
            }
            watcher = task
            let (updates, failed) = try await task.value
            guard start == revision, workspace.observing else { return }
            historyError = failed
            if !updates.isEmpty {
                try store.transaction { for job in updates { try store.save(job) } }
                try load()
            }
        } catch is CancellationError {
        } catch { historyError = true }
    }

    func refresh() async {
        guard !checking, prepared == nil, let path = workspace.folder, let store else { return }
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
        inspection = snapshot
        gemini = await quota.value
        workspace.lookups += 1
        do { try store.save(workspace) } catch { storageError() }
        for job in jobs where job.resumable && job.id != active {
            guard let client = try? Codex(folder: folder) else { break }
            defer { client.close() }
            if let restored = try? await client.recover(job), restored != job {
                do { try store.save(restored); try load() } catch { storageError() }
            }
        }
    }

    func compose() {
        guard !sample, active == nil, !managing else { return }
        draftError = nil
        if case .assistant(let assistant) = screen, assistant.manual, draft.request.isEmpty {
            draft.assistant = assistant
        }
        composing = true
        if inspection == nil || (inspection?.checked.timeIntervalSinceNow ?? 0) < -120 {
            Task { await refresh() }
        }
    }

    func review() async {
        guard !checking, let path = workspace.folder, active == nil, prepared == nil, draft.valid,
              draft.assistant == .codex else { return }
        draftError = nil
        checking = true
        defer { checking = false }
        do {
            let client = try Codex(folder: URL(fileURLWithPath: path))
            prepared = client
            let snapshot = try await client.prepare()
            guard prepared === client else { return }
            inspection = snapshot
        } catch {
            discardReview()
            draftError = tr("전송 보류 · 로그인과 모델, 남은 한도를 확인해 주세요.",
                            "On hold. Check your sign-in, model and quota.")
        }
    }

    func discardReview() {
        prepared?.close()
        prepared = nil
        inspection?.profile = nil
    }

    func attach(example: Bool = false) {
        guard let path = workspace.folder else { return }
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
        if active != nil || !draft.valid || store == nil { return false }
        if draft.assistant.manual { return true }
        return draft.assistant == .codex && !checking && inspection?.profile != nil && inspection?.exhausted == false
    }

    func send() async {
        guard canSubmit, let path = workspace.folder, let store else { return }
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
            if var saved = jobs.first(where: { $0.id == job.id }) {
                saved.stage = .uncertain
                update(saved)
            } else {
                draftError = tr("전송 보류 · 연결과 설정을 다시 확인해 주세요.", "On hold. Check the connection and settings.")
                inspection = nil
            }
        }
    }

    private func reveal(_ job: Job) throws {
        try load()
        navigate(.all)
        selected = job.id
        composing = false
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
        guard let live, var job = jobs.first(where: { $0.id == active }) else { return }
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
