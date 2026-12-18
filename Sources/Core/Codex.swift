import Foundation
import CryptoKit

struct Profile: Equatable {
    let model: String
    let effort: String
    let sandbox: String
    let approval: String
    let subscription: String
    var summary: String { [subscription, model, effort, sandbox, approval].joined(separator: " · ") }

    init(thread: Object, subscription: String, folder: URL) throws {
        guard let model = thread.text("model"), let effort = thread.text("reasoningEffort"),
              let sandbox = thread.object("sandbox").text("type"), let approval = thread.text("approvalPolicy"),
              thread.text("cwd") == folder.path,
              thread.text("modelProvider") == "openai" else { throw DashboardError.blocked }
        self.subscription = subscription
        self.model = model
        self.effort = effort
        self.sandbox = sandbox
        self.approval = approval
    }
}

struct Inspection {
    var model: String?
    var profile: Profile?
    var configuration: ModelSettings?
    var accountSettings: Data?
    var limits: [Limit] = []
    var exhausted = false
    var checked = Date()
    var subscription: Result<String, SubscriptionIssue> = .failure(.unverified)
}

struct Permission {
    var id: Any
    var action: String
    var reason: String?
}

@MainActor final class Codex {
    private let rpc: any CodexTransport
    private let folder: URL
    private var threadID = ""
    private var turnID = ""
    private var queue: [Permission] = []
    var permission: Permission? { queue.first }
    private var patches: [String: String] = [:]

    convenience init(folder: URL) throws {
        try self.init(folder: folder, rpc: RPC(folder: folder))
    }

    init(folder: URL, rpc: any CodexTransport) {
        self.folder = folder
        self.rpc = rpc
    }

    func close() { rpc.close() }

    private var reviewed: Profile?
    private var selected: ModelChoice?
    private var approvedSettings: Data?
    private var submitted = false
    private var previous: Job?

    private func snapshot() async throws -> (Inspection, Data) {
        try PlanAccess.checkEnvironment(.codex)
        let account = try await rpc.request("account/read", [:]).object("account")
        let config = try await rpc.request("config/read", ["cwd": folder.path]).object("config")
        let quota: Object
        if account.text("type") == "chatgpt" {
            quota = (try? await rpc.request("account/rateLimits/read", [:])) ?? [:]
        } else { quota = [:] }
        var info = Inspection(model: config.text("model"), limits: Limit.codex(quota))
        info.configuration = ModelSettings(codex: config)
        info.exhausted = quota["ordinaryUsageAllowed"] as? Bool == false || info.limits.contains { $0.remaining == 0 }
        do { info.subscription = .success(try PlanAccess.codex(account: account, config: config, quota: quota)) }
        catch let issue as SubscriptionIssue {
            info.subscription = .failure(issue)
            if issue == .exhausted { info.exhausted = true }
        }
        let bytes = try JSONSerialization.data(withJSONObject: ["settings": config, "account": account],
                                                options: [.sortedKeys])
        let fingerprint = Data(SHA256.hash(data: bytes))
        info.accountSettings = fingerprint
        return (info, fingerprint)
    }

    // Browsing and quota refresh never open a thread, even an ephemeral one.
    func inspect() async throws -> Inspection {
        try await rpc.initialize()
        return try await snapshot().0
    }

    // One thread for the review and send steps. Inherit all effective settings.
    func prepare(resuming prior: Job? = nil, ephemeral: Bool = false, choice: ModelChoice? = nil) async throws -> Inspection {
        guard threadID.isEmpty else { throw DashboardError.blocked }
        try await rpc.initialize()
        let (snapshot, fingerprint) = try await snapshot()
        let subscription = try snapshot.subscription.get()
        try choice?.validate(for: .codex)
        var options: Object = ["cwd": folder.path]
        if let choice {
            options["model"] = choice.model
            if !choice.effort.isEmpty { options["config"] = ["model_reasoning_effort": choice.effort] }
        } else if prior?.choice != nil, let config = snapshot.configuration, !config.model.isEmpty {
            options["model"] = config.model
            if !config.effort.isEmpty { options["config"] = ["model_reasoning_effort": config.effort] }
        }
        let response: Object
        if let prior {
            guard prior.project == folder.path, prior.assistant == .codex, !prior.external,
                  prior.canContinue, let thread = prior.thread, let turn = prior.turn else {
                throw DashboardError.blocked
            }
            options["threadId"] = thread
            response = try await rpc.request("thread/resume", options)
            let restored = response.object("thread")
            guard restored.text("id") == thread, restored.text("cwd") == folder.path,
                  restored.objects("turns").last?.text("id") == turn else { throw DashboardError.changed }
            previous = prior
        } else {
            if ephemeral { options["ephemeral"] = true }
            response = try await rpc.request("thread/start", options)
        }
        guard let id = response.object("thread").text("id") else { throw DashboardError.connection }
        threadID = id
        var info = snapshot
        info.profile = try Profile(thread: response, subscription: subscription, folder: folder)
        if let model = options.text("model"), info.profile?.model != model { throw DashboardError.changed }
        if let effort = options.object("config").text("model_reasoning_effort"), info.profile?.effort != effort {
            throw DashboardError.changed
        }
        selected = choice
        reviewed = info.profile
        approvedSettings = fingerprint
        return info
    }

    func recover(_ saved: Job) async throws -> Job {
        guard let thread = saved.thread, saved.resumable else { return saved }
        try await rpc.initialize()
        let response = try await rpc.request("thread/read", ["threadId": thread, "includeTurns": true]).object("thread")
        let candidates = response.objects("turns")
        guard response.text("id") == thread, response.text("cwd") == saved.project else { return saved }
        let turn: Object
        if let id = saved.turn {
            guard let found = candidates.first(where: { $0.text("id") == id }) else { return saved }
            turn = found
        } else if saved.resumed == true {
            guard let previous = saved.precedingTurn, candidates.count >= 2,
                  candidates[candidates.count - 2].text("id") == previous, let last = candidates.last,
                  last.text("id") != nil, last.text("id") != previous,
                  let message = last.objects("items").first(where: { $0.text("type") == "userMessage" }),
                  let text = message.objects("content").first?.text("text"), saved.matchesMessage(text)
            else { return saved }
            turn = last
        } else {
            guard candidates.count == 1, let only = candidates.first else { return saved }
            turn = only
        }
        var job = saved
        job.turn = turn.text("id")
        finish(&job, turn: turn)
        if job.stage == .uncertain || job.stage == .stopUnconfirmed { return saved }
        return job
    }

    func submit(_ draft: Job, text: String, expected: Profile, save: (Job, Permission?) throws -> Void) async throws {
        guard !submitted, !threadID.isEmpty, reviewed == expected, draft.choice == selected, draft.assistant == .codex else { throw DashboardError.blocked }
        if let previous, previous.chatID != draft.chatID { throw DashboardError.changed }
        submitted = true
        let (live, fingerprint) = try await snapshot()
        guard try live.subscription.get() == expected.subscription, fingerprint == approvedSettings,
              !live.exhausted, folder.path == draft.project
        else { throw DashboardError.changed }
        var job = draft
        job.profile = expected.summary
        job.model = expected.model
        job.thread = threadID
        job.resumed = previous != nil
        job.messageDigest = Data(SHA256.hash(data: Data(text.utf8)))
        job.precedingTurn = previous?.turn
        try save(job, nil) // This commit must succeed before the only turn/start.
        let input: [Object] = [["type": "text", "text": text]]
        var params: Object = ["threadId": threadID, "input": input]
        if selected != nil {
            params["model"] = expected.model
            params["effort"] = expected.effort
        }
        let turn = try await rpc.request("turn/start", params).object("turn")
        guard let id = turn.text("id") else { throw DashboardError.noReply }
        turnID = id
        job.turn = id
        job.stage = .running
        try save(job, nil)
        while true {
            let frame = try await rpc.event()
            if stopRequested, frame.text("id") == "cancel", frame["error"] != nil {
                throw DashboardError.noReply
            }
            guard let method = frame.text("method") else { continue }
            let params = frame.object("params")
            if let key = frame["id"] {
                guard params.text("threadId") == threadID, params.text("turnId") == id,
                      ["item/commandExecution/requestApproval", "item/fileChange/requestApproval"].contains(method),
                      !stopRequested else {
                    try rpc.write(["id": key, "error": ["code": -32601, "message": "Unsupported request"]])
                    continue
                }
                guard let action = params.text("command") ?? patches[params.text("itemId") ?? ""],
                      !action.isEmpty, params.text("grantRoot") == nil else {
                    try rpc.write(["id": key, "result": ["decision": "decline"]])
                    continue
                }
                queue.append(Permission(id: key, action: action, reason: params.text("reason")))
                job.stage = .approval
                try save(job, permission)
                continue
            }
            guard params.text("threadId") == threadID else { continue }
            switch method {
            case "item/started" where params.text("turnId") == id:
                let item = params.object("item")
                if item.text("type") == "fileChange", let key = item.text("id") {
                    patches[key] = item.objects("changes").compactMap { change in
                        guard let path = change.text("path"), let diff = change.text("diff") else { return nil }
                        return path + "\n" + diff
                    }.joined(separator: "\n\n")
                }
            case "thread/tokenUsage/updated" where params.text("turnId") == id:
                let usage = params.object("tokenUsage").object("total")
                if let input = usage["inputTokens"] as? Int, let output = usage["outputTokens"] as? Int {
                    let total = Usage(input: input, output: output, cached: usage["cachedInputTokens"] as? Int,
                                      cacheWrite: usage["cacheWriteInputTokens"] as? Int,
                                      thinking: usage["reasoningOutputTokens"] as? Int)
                    job.sessionUsage = total
                    let baseline = previous?.sessionUsage ?? (previous?.resumed == true ? nil : previous?.usage)
                    job.usage = previous == nil ? total : total.since(baseline)
                    if stopRequested { job.stopRequested = true }
                    job.stage = stopRequested ? .stopping : permission == nil ? .running : .approval
                    try save(job, permission)
                }
            case "item/completed" where params.text("turnId") == id:
                let item = params.object("item")
                if item.text("type") == "agentMessage", item.text("phase") != "commentary" {
                    job.result = item.text("text")
                }
            case "turn/completed" where params.object("turn").text("id") == id:
                if stopRequested { job.stopRequested = true }
                finish(&job, turn: params.object("turn"))
                try save(job, nil)
                return
            default: continue
            }
        }
    }

    private var stopRequested = false
    func respond(allow: Bool) throws {
        guard let permission else { throw DashboardError.noReply }
        try rpc.write(["id": permission.id, "result": ["decision": allow ? "accept" : "decline"]])
        queue.removeFirst()
    }

    func stop() throws {
        guard !turnID.isEmpty, !stopRequested else { throw DashboardError.noReply }
        try rpc.write(["method": "turn/interrupt", "id": "cancel", "params": ["threadId": threadID, "turnId": turnID]])
        stopRequested = true
        rpc.setTimeout(15)
        queue.removeAll()
    }

    private func finish(_ job: inout Job, turn: Object) {
        job.updated = Date()
        switch turn.text("status") {
        case "completed":
            let answer = turn.objects("items").last { $0.text("type") == "agentMessage" && $0.text("phase") != "commentary" }
            job.result = answer?.text("text") ?? job.result
            job.stage = job.result?.isEmpty == false ? .finished : .uncertain
        case "interrupted":
            job.stage = .stopped
            job.stopRequested = true
            job.result = nil
        case "failed": job.stage = .failed
        default: job.lostContact()
        }
    }
}
