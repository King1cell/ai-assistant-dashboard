import Foundation
import CryptoKit

struct CommandReview: Equatable {
    let assistant: Assistant
    let folder: URL
    let executable: URL
    let model: String
    let effort: String
    let settings: Data
    let subscription: String
    var commandWildcard = false
    var permissionMode: String?
    var customRules = false
    var choice: ModelChoice?

    static func inspect(_ assistant: Assistant, at folder: URL, choice: ModelChoice? = nil) throws -> Self {
        // Recheck identity at send without repeating the quota command from review.
        try checkAccount(assistant, at: folder, includeClaudeQuota: false, choice: choice).review
    }

    // Quota percentages can change between review and send. Compare the identity and policy only.
    static func checkAccount(_ assistant: Assistant, at folder: URL,
                             includeClaudeQuota: Bool = true, choice: ModelChoice? = nil) throws -> (review: Self, limits: [Limit]) {
        try choice?.validate(for: assistant)
        try PlanAccess.checkEnvironment(assistant)
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch assistant {
        case .claude:
            guard let url = LocalTool.claude else { throw DashboardError.connection }
            var model: String?
            var effort = ""
            var mode: String?
            var customRules = false
            var hash = SHA256()
            for config in [home, folder].map({ $0.appendingPathComponent(".claude/settings.json") }) +
                [folder.appendingPathComponent(".claude/settings.local.json")] {
                guard FileManager.default.fileExists(atPath: config.path) else { continue }
                let bytes = try Data(contentsOf: config)
                hash.update(data: bytes)
                guard let values = try JSONSerialization.jsonObject(with: bytes) as? Object else { throw DashboardError.changed }
                try PlanAccess.checkClaudeSettings(values)
                model = values.text("model") ?? model
                effort = values.text("effortLevel") ?? effort
                let permissions = values.object("permissions")
                mode = permissions.text("defaultMode") ?? mode
                customRules = customRules || hasRules(permissions)
            }
            let status = try query(url, ["auth", "status", "--json"], at: folder, loginStatus: true)
            let subscription = try PlanAccess.claude(status)
            // Bind review to this login without retaining the address or organization.
            let identity = ["email", "orgId", "planTier"].compactMap { status.text($0) }
            hash.update(data: try JSONEncoder().encode(identity))
            let environment = ProcessInfo.processInfo.environment
            model = environment["ANTHROPIC_MODEL"] ?? model
            effort = environment["CLAUDE_CODE_EFFORT_LEVEL"] ?? effort
            let review = Self(assistant: assistant, folder: folder, executable: url, model: choice?.model ?? model ?? "Claude Code",
                              effort: choice?.effort ?? effort, settings: Data(hash.finalize()), subscription: subscription,
                              permissionMode: mode, customRules: customRules, choice: choice)
            let limits = includeClaudeQuota ? claudeQuota(url, at: folder) : []
            return (review, limits)
        case .gemini:
            guard let url = LocalTool.antigravity else { throw DashboardError.connection }
            // A pre-authorized command may never reach the ACP permission handler.
            // Compare only the relevant policy, excluding unrelated workspace history.
            let file = home.appendingPathComponent(".gemini/antigravity-cli/settings.json")
            var policy = Object()
            if FileManager.default.fileExists(atPath: file.path) {
                guard let values = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Object
                else { throw DashboardError.changed }
                try PlanAccess.checkAntigravitySettings(values)
                policy = values.filter { ["permissions", "agentMode", "toolPermission"].contains($0.key) }
            }
            let login = try run(url, ["login", "--status"], at: folder)
            guard login.status == 0 else { throw SubscriptionIssue.signedOut }
            let line = String(decoding: login.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            try PlanAccess.googleLogin(line)
            let limits = try Limit.gemini(folder: folder)
            try PlanAccess.checkGeminiQuota(limits)
            let envelope = try query(url, ["--print", "/model", "--output-format", "json"], at: folder)
            let command = envelope.object("command")
            let info = command.object("data")
            guard command.text("name") == "model", envelope["num_turns"] as? Int == 0,
                  let model = info.text("id"), model.lowercased().hasPrefix("gemini-")
            else { throw SubscriptionIssue.unverified }
            var hash = SHA256()
            hash.update(data: login.data)
            hash.update(data: try JSONSerialization.data(withJSONObject: policy, options: .sortedKeys))
            let allowed = policy.object("permissions")["allow"] as? [String] ?? []
            let review = Self(assistant: assistant, folder: folder, executable: url, model: choice?.model ?? model,
                              effort: choice?.effort ?? info.text("effort") ?? "", settings: Data(hash.finalize()),
                              subscription: "Google · Antigravity", commandWildcard: allowed.contains("command(*)"),
                              permissionMode: policy.text("toolPermission"),
                              customRules: hasRules(policy.object("permissions")), choice: choice)
            return (review, limits)
        default: throw DashboardError.blocked
        }
    }

    private static func hasRules(_ permissions: Object) -> Bool {
        ["allow", "ask", "deny"].contains { !(permissions[$0] as? [String] ?? []).isEmpty }
    }

    // Only the built-in /usage command runs in safe mode. Normal turns keep the user's tools and hooks.
    private static func claudeQuota(_ url: URL, at folder: URL) -> [Limit] {
        let args = ["-p", "--max-turns", "0", "--no-session-persistence", "--safe-mode",
                    "--strict-mcp-config", "--tools", "", "--output-format", "stream-json", "--verbose", "/usage"]
        guard let output = try? run(url, args, at: folder), output.status == 0 else { return [] }
        return Limit.claude(output.data)
    }

    private static func query(_ url: URL, _ arguments: [String], at folder: URL, loginStatus: Bool = false) throws -> Object {
        let result = try run(url, arguments, at: folder)
        guard let response = try JSONSerialization.jsonObject(with: result.data) as? Object else { throw DashboardError.connection }
        if loginStatus, response["loggedIn"] as? Bool == false { throw SubscriptionIssue.signedOut }
        guard result.status == 0 else { throw DashboardError.connection }
        return response
    }

    static func run(_ url: URL, _ arguments: [String], at folder: URL, input: Data? = nil) throws -> (data: Data, status: Int32) {
        let process = LocalTool.process(url, arguments, folder: folder, skipObsidianSummary: input != nil)
        let output = Pipe()
        process.standardOutput = output
        let pipe = input.map { _ in Pipe() }
        if let pipe { process.standardInput = pipe } else { process.standardInput = FileHandle.nullDevice }
        try process.run()
        if let pipe, let input {
            defer { try? pipe.fileHandleForWriting.close() }
            try pipe.fileHandleForWriting.write(contentsOf: input)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 16) {
            if process.isRunning { process.terminate() }
        }
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return (data, process.terminationStatus)
    }
}

// Keep stdin open for the duration of one approved turn. A closed pipe is never a stop receipt.
@MainActor final class CommandAgent {
    private var channel: RPC?
    private var interrupt: Object?
    private var stopping = false
    private var pending: [(permission: Permission, allow: Object, deny: Object)] = []
    var permission: Permission? { pending.first?.permission }

    func respond(allow: Bool) throws {
        guard !stopping, let channel, let first = pending.first else { throw DashboardError.noReply }
        try channel.write(allow ? first.allow : first.deny)
        pending.removeFirst()
    }

    func stop() throws {
        guard let channel, let interrupt, !stopping else { throw DashboardError.noReply }
        try channel.write(interrupt)
        stopping = true
        pending.removeAll()
        channel.setTimeout(15)
    }

    func submit(_ draft: Job, text: String, expected: CommandReview,
                resuming prior: Job? = nil, save: (Job) throws -> Void) async throws {
        let folder = URL(fileURLWithPath: draft.project)
        let check = try await Task.detached { try CommandReview.inspect(draft.assistant, at: folder, choice: draft.choice) }.value
        guard channel == nil, expected == check, draft.stage == .sending else { throw DashboardError.changed }
        var job = draft
        if let prior {
            guard prior.project == draft.project, prior.chatID == draft.chatID, prior.assistant == draft.assistant,
                  prior.canContinue, let id = prior.thread, UUID(uuidString: id) != nil
            else { throw DashboardError.blocked }
            job.resumed = true
        }
        let claude = check.assistant == .claude
        job.profile = [check.subscription, check.model, check.effort]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        job.messageDigest = Data(SHA256.hash(data: Data(text.utf8)))
        let session = prior?.thread?.lowercased() ?? UUID().uuidString.lowercased()
        var args = claude ? ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                             "--verbose", "--permission-prompt-tool", "stdio",
                             prior == nil ? "--session-id" : "--resume", session] : ["acp", "--stdio"]
        if claude, let choice = check.choice {
            args += ["--model", choice.model]
            if !choice.effort.isEmpty { args += ["--effort", choice.effort] }
        }
        let process = LocalTool.process(check.executable, args, folder: folder, skipObsidianSummary: claude)
        let rpc = try RPC(process: process)
        channel = rpc
        defer { rpc.close(); pending.removeAll() }
        let prompt: Object
        if claude {
            job.thread = session
            job.turn = job.id.lowercased()
            prompt = ["type": "user", "uuid": job.id.lowercased(), "session_id": session,
                      "parent_tool_use_id": NSNull(), "message": ["role": "user", "content": text]]
            interrupt = ["type": "control_request", "request_id": job.id, "request": ["subtype": "interrupt"]]
        } else {
            var ordinal = 1
            var lastMessage: String?
            let id = try await Antigravity.open(rpc, folder: folder, existing: prior?.thread, expected: check,
                                                restoreDefault: prior?.choice != nil && check.choice == nil) {
                if $0.text("sessionUpdate") == "user_message_chunk" {
                    ordinal += 1
                    lastMessage = $0.object("content").text("text")
                }
            }
            if let prior, let number = prior.promptOrdinal {
                guard ordinal == number + 1, let lastMessage, prior.matchesMessage(lastMessage) else {
                    throw DashboardError.changed
                }
            }
            job.promptOrdinal = ordinal
            job.thread = id
            job.model = check.model
            prompt = ["jsonrpc": "2.0", "method": "session/prompt", "id": 3,
                      "params": ["sessionId": id, "prompt": [["type": "text", "text": text]]]]
            interrupt = ["jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": id]]
        }
        try save(job)
        try rpc.write(prompt)
        job.stage = .running
        try save(job)
        if claude {
            try await readClaude(rpc, job: &job, save: save)
        } else {
            try await readGemini(rpc, job: &job, save: save)
        }
        pending.removeAll()
        if stopping { job.stopRequested = true }
        job.updated = Date()
        try save(job)
    }

    private func readClaude(_ rpc: RPC, job: inout Job, save: (Job) throws -> Void) async throws {
        var cancelled = false
        while true {
            let frame = try await rpc.event()
            if frame.text("type") == "control_response" {
                let receipt = frame.object("response")
                if stopping, receipt.text("request_id") == job.id, receipt.text("subtype") == "success" {
                    cancelled = true
                }
                continue
            }
            if frame.text("type") == "control_cancel_request", let key = frame.text("request_id") {
                pending.removeAll { $0.permission.id as? String == key }
                if !stopping {
                    job.stage = pending.isEmpty ? .running : .approval
                    try save(job)
                }
                continue
            }
            if frame.text("type") == "control_request", let key = frame.text("request_id") {
                let request = frame.object("request")
                let input = request.object("input")
                func reply(_ response: Object) -> Object {
                    ["type": "control_response", "response": ["subtype": "success", "request_id": key, "response": response]]
                }
                let deny = reply(["behavior": "deny", "message": "Not approved"])
                guard !stopping, request.text("subtype") == "can_use_tool", let name = request.text("tool_name"),
                      let action = Self.describe(name, input) else { try rpc.write(deny); continue }
                pending.append((Permission(id: key, action: action, reason: nil),
                                reply(["behavior": "allow", "updatedInput": input]), deny))
                job.stage = .approval
                try save(job)
                continue
            }
            guard frame.text("session_id")?.lowercased() == job.thread else { continue }
            if frame.text("type") == "system", frame.text("subtype") == "init" {
                job.model = frame.text("model")
                if !stopping { try save(job) }
            }
            guard frame.text("type") == "result" else { continue }
            if let message = frame.text("user_message_uuid"), message.lowercased() != job.turn {
                throw DashboardError.noReply
            }
            let models = frame.object("modelUsage").keys.sorted()
            if !models.isEmpty { job.model = models.joined(separator: ", ") }
            job.usage = Usage(command: frame.object("usage"))
            if stopping && cancelled && frame["is_error"] as? Bool == true {
                job.stopRequested = true
                let saved = job
                let receipt = await Task.detached { try? ClaudeHistory().receipt(saved) }.value
                if let receipt { job = receipt } else { job.stage = .stopUnconfirmed }
            } else if frame["is_error"] as? Bool == false, let value = frame.text("result"), !value.isEmpty {
                job.result = value
                job.stage = .finished
            } else { job.stage = stopping ? .stopUnconfirmed : .failed }
            return
        }
    }

    private func readGemini(_ rpc: RPC, job: inout Job, save: (Job) throws -> Void) async throws {
        var answer = ""
        while true {
            let frame = try await rpc.event()
            let params = frame.object("params")
            if let method = frame.text("method") {
                guard params.text("sessionId") == job.thread else { continue }
                if method == "session/request_permission", let key = frame["id"] {
                    func reply(_ option: String?) -> Object {
                        let outcome = option.map { ["outcome": "selected", "optionId": $0] } ?? ["outcome": "cancelled"]
                        return ["jsonrpc": "2.0", "id": key, "result": ["outcome": outcome]]
                    }
                    let tool = params.object("toolCall")
                    let options = params.objects("options")
                    let deny = reply(options.first { $0.text("kind") == "reject_once" }?.text("optionId"))
                    guard !stopping, let title = tool.text("title"),
                          let action = Self.describe(title, tool.object("rawInput")),
                          let once = options.first(where: { $0.text("kind") == "allow_once" })?.text("optionId")
                    else { try rpc.write(deny); continue }
                    pending.append((Permission(id: key, action: action, reason: nil), reply(once), deny))
                    job.stage = .approval
                    try save(job)
                }
                let update = params.object("update")
                if update.text("sessionUpdate") == "agent_message_chunk" {
                    answer += update.object("content").text("text") ?? ""
                    guard answer.utf8.count <= 32 * 1024 * 1024 else { throw DashboardError.noReply }
                }
                continue
            }
            guard frame["id"] as? Int == 3 else { continue }
            guard let result = frame["result"] as? Object else { throw DashboardError.noReply }
            job.usage = Usage(command: result.object("usage")) ??
                Usage(command: result.object("_meta").object("antigravity").object("turnUsage"))
            switch result.text("stopReason") {
            case "cancelled": job.stage = .stopped
            case "end_turn" where !answer.isEmpty:
                job.stage = .finished
                job.result = answer
            default: job.stage = stopping ? .stopUnconfirmed : .failed
            }
            return
        }
    }

    private static func describe(_ title: String, _ input: Object) -> String? {
        guard !title.isEmpty, !input.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]),
              data.count <= 65536, let detail = String(data: data, encoding: .utf8) else { return nil }
        return title + "\n" + detail
    }
}

extension Usage {
    init?(command data: Object) {
        guard let input = (data["input_tokens"] ?? data["inputTokens"]) as? Int,
              let output = (data["output_tokens"] ?? data["outputTokens"]) as? Int, input >= 0, output >= 0 else { return nil }
        self.init(input: input, output: output,
                  cached: (data["cache_read_input_tokens"] ?? data["cache_read_tokens"] ?? data["cachedReadTokens"]) as? Int,
                  cacheWrite: (data["cache_creation_input_tokens"] ?? data["cachedWriteTokens"]) as? Int,
                  thinking: (data["thinking_tokens"] ?? data["thoughtTokens"]) as? Int)
    }
}
