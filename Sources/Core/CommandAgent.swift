import Foundation
import CryptoKit

struct CommandReview: Equatable {
    let assistant: Assistant
    let folder: URL
    let executable: URL
    let model: String
    let effort: String
    let settings: Data

    static func inspect(_ assistant: Assistant, at folder: URL) throws -> Self {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch assistant {
        case .claude:
            guard let url = LocalTool.claude else { throw DashboardError.connection }
            let status = try query(url, ["auth", "status", "--json"], at: folder)
            guard status["loggedIn"] as? Bool == true, status.text("authMethod") == "claude.ai",
                  status.text("apiProvider") == "firstParty" else { throw DashboardError.blocked }
            var model: String?
            var effort = ""
            var hash = SHA256()
            for config in [home, folder].map({ $0.appendingPathComponent(".claude/settings.json") }) +
                [folder.appendingPathComponent(".claude/settings.local.json")] {
                guard FileManager.default.fileExists(atPath: config.path) else { continue }
                let bytes = try Data(contentsOf: config)
                hash.update(data: bytes)
                guard let values = try JSONSerialization.jsonObject(with: bytes) as? Object else { throw DashboardError.changed }
                model = values.text("model") ?? model
                effort = values.text("effortLevel") ?? effort
            }
            model = ProcessInfo.processInfo.environment["ANTHROPIC_MODEL"] ?? model
            return Self(assistant: assistant, folder: folder, executable: url, model: model ?? "Claude Code",
                        effort: effort, settings: Data(hash.finalize()))
        case .gemini:
            guard let url = LocalTool.antigravity else { throw DashboardError.connection }
            let envelope = try query(url, ["--print", "/model", "--output-format", "json"], at: folder)
            let command = envelope.object("command")
            let info = command.object("data")
            guard command.text("name") == "model", envelope["num_turns"] as? Int == 0,
                  let model = info.text("id"), model.lowercased().hasPrefix("gemini-"),
                  !((try? Limit.gemini(folder: folder)) ?? []).contains(where: { $0.remaining == 0 })
            else { throw DashboardError.blocked }
            return Self(assistant: assistant, folder: folder, executable: url, model: model,
                        effort: info.text("effort") ?? "", settings: Data())
        default: throw DashboardError.blocked
        }
    }

    private static func query(_ url: URL, _ arguments: [String], at folder: URL) throws -> Object {
        let process = LocalTool.process(url, arguments, folder: folder)
        let output = Pipe()
        process.standardOutput = output
        process.standardInput = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 16) {
            if process.isRunning { process.terminate() }
        }
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let response = try JSONSerialization.jsonObject(with: data) as? Object else { throw DashboardError.connection }
        return response
    }
}

// Both providers receive one message through stdin. Responses never enter shell arguments.
@MainActor final class CommandAgent {
    private var current: Process?
    private var stopping = false

    func stop() {
        guard let current, current.isRunning else { return }
        stopping = true
        current.terminate()
    }

    func submit(_ draft: Job, text: String, expected: CommandReview,
                resuming prior: Job? = nil, save: (Job) throws -> Void) async throws {
        let folder = URL(fileURLWithPath: draft.project)
        let check = try await Task.detached { try CommandReview.inspect(draft.assistant, at: folder) }.value
        guard current == nil, expected == check else { throw DashboardError.changed }

        var job = draft
        guard check.assistant == draft.assistant else { throw DashboardError.changed }
        if let prior {
            guard prior.project == draft.project, prior.chatID == draft.chatID, prior.assistant == draft.assistant,
                  !prior.external, prior.stage == .finished, let id = prior.thread, UUID(uuidString: id) != nil
            else { throw DashboardError.blocked }
            job.resumed = true
        }
        let claude = job.assistant == .claude
        let payload: Data
        let args: [String]
        if claude {
            let session = prior?.thread?.lowercased() ?? UUID().uuidString.lowercased()
            job.thread = session
            args = ["-p", "--output-format", "json", prior == nil ? "--session-id" : "--resume", session, "--permission-prompts", "none"]
            payload = Data(text.utf8)
        } else {
            args = ["--input-format", "stream-json", "--output-format", "stream-json", "--model", check.model]
                + (prior?.thread.map { ["--conversation", $0] } ?? [])
            payload = try JSONSerialization.data(withJSONObject: ["event": "user", "message": ["content": text]]) + Data([10])
        }
        job.profile = [claude ? "Claude Code" : "Antigravity", check.model, check.effort]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let process = LocalTool.process(check.executable, args, folder: folder)
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try save(job)
        current = process
        defer {
            if process.isRunning { process.terminate() }
            current = nil
        }
        try process.run()
        let reader = Task.detached(priority: .utility) { () throws -> Data in
            var data = Data()
            while let block = try output.fileHandleForReading.read(upToCount: 65536), !block.isEmpty {
                guard data.count + block.count <= 32 * 1024 * 1024 else {
                    if process.isRunning { process.terminate() }
                    throw DashboardError.noReply
                }
                data.append(block)
            }
            process.waitUntilExit()
            return data
        }
        let writer = Task.detached {
            defer { try? input.fileHandleForWriting.close() }
            try input.fileHandleForWriting.write(contentsOf: payload)
        }
        job.stage = .running
        job.updated = Date()
        try save(job)
        try await writer.value
        let data = try await reader.value
        job.updated = Date()
        if stopping && process.terminationReason == .uncaughtSignal {
            job.stage = .stopped
        } else if claude, let response = try? JSONSerialization.jsonObject(with: data) as? Object,
                  response.text("session_id")?.lowercased() == job.thread {
            let models = response.object("modelUsage").keys.sorted()
            if !models.isEmpty { job.model = models.joined(separator: ", ") }
            Self.setUsage(&job, response.object("usage"))
            job.result = response.text("result")
            job.stage = response["is_error"] as? Bool == false && process.terminationStatus == 0 &&
                job.result?.isEmpty == false ? .finished : .failed
        } else if !claude {
            job.stage = .uncertain
            for line in data.split(separator: 10) {
                guard let frame = try? JSONSerialization.jsonObject(with: line) as? Object else { continue }
                if frame.text("event") == "init" {
                    job.model = frame.object("init").text("model")
                    job.thread = frame.text("conversation_id")
                }
                guard frame.text("event") == "result" else { continue }
                let result = frame.object("result")
                job.model = result.text("model") ?? job.model
                job.thread = result.text("conversation_id") ?? job.thread
                job.result = result.text("response")
                Self.setUsage(&job, result.object("usage"))
                job.stage = result.text("status") == "SUCCESS" && job.result?.isEmpty == false ? .finished : .failed
            }
            if let prior, job.thread != prior.thread {
                job.stage = .uncertain
                job.result = nil
            }
        } else { job.stage = .uncertain }
        try save(job)
    }

    private static func setUsage(_ job: inout Job, _ data: Object) {
        if let input = data["input_tokens"] as? Int, let output = data["output_tokens"] as? Int {
            job.usage = Usage(input: input, output: output,
                              cached: data["cache_read_input_tokens"] as? Int ?? data["cache_read_tokens"] as? Int,
                              cacheWrite: data["cache_creation_input_tokens"] as? Int,
                              thinking: data["thinking_tokens"] as? Int)
        }
    }
}
