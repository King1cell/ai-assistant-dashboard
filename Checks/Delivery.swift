import Foundation

// Scripted provider boundary. No subprocess, network, account or user settings.
@MainActor private final class DroppedConnection: CodexTransport {
    let folder: URL
    var model = "example"
    var requests = [String]()
    init(_ folder: URL) { self.folder = folder }
    func initialize() async throws {}
    func close() {}
    func write(_ frame: Object) throws { throw DashboardError.noReply }
    func event() async throws -> Object { throw DashboardError.noReply }

    func request(_ method: String, _ params: Object) async throws -> Object {
        requests.append(method)
        switch method {
        case "account/read": return ["account": ["type": "chatgpt"]]
        case "account/rateLimits/read": return [:]
        case "config/read": return ["config": ["model": model]]
        case "thread/start", "thread/resume":
            let turns = method == "thread/start" ? [] : [["id": "example-turn"]]
            return ["thread": ["id": "example-thread", "cwd": folder.path, "turns": turns], "model": model, "reasoningEffort": "high",
                    "cwd": folder.path, "modelProvider": "openai", "approvalPolicy": "on-request",
                    "sandbox": ["type": "readOnly"]]
        case "turn/start": throw DashboardError.noReply
        case "thread/read":
            let item: Object = ["type": "agentMessage", "text": "Agenda"]
            let turn: Object = ["id": "example-turn", "status": "completed", "items": [item]]
            return ["thread": ["id": "example-thread", "cwd": folder.path, "turns": [turn]]]
        default: throw DemoChecks.Failure.unmet(method)
        }
    }
}

extension DemoChecks {
    @MainActor static func verifyDelivery(project: URL, directory: URL) async throws {
        let endpoint = DroppedConnection(project)
        let reader = Codex(folder: project, rpc: endpoint)
        for _ in 0..<3 { _ = try await reader.inspect() }
        try require(!endpoint.requests.contains("turn/start") && !endpoint.requests.contains("thread/start"),
                    "R04 repeated refresh opens no session or turn")

        let request = Job(project: project.path, assistant: .codex, stage: .sending, request: "Topics")
        let changed = Codex(folder: project, rpc: endpoint)
        guard let original = try await changed.prepare().profile else { throw Failure.unmet("R02 missing profile") }
        endpoint.model = "different"
        do {
            try await changed.submit(request, text: "Topics", expected: original) { _, _ in throw Failure.unmet("R02 sent") }
            throw Failure.unmet("R02 ignored change")
        } catch DashboardError.changed {}
        try require(!endpoint.requests.contains("turn/start"), "R02 changed conditions hold the request")

        let sender = Codex(folder: project, rpc: endpoint)
        guard let profile = try await sender.prepare().profile else { throw Failure.unmet("R02 missing profile") }
        do {
            let db = try Store(directory: directory)
            try await sender.submit(request, text: "Topics", expected: profile) { job, _ in try db.insert(job) }
            throw Failure.unmet("R03 unexpected acknowledgement")
        } catch DashboardError.noReply {}

        let reopened = try Store(directory: directory)
        guard let pending = try reopened.jobs().first else { throw Failure.unmet("R03 lost receipt") }
        try require(pending.id == request.id && pending.turn == nil && pending.thread != nil,
                    "R03 attempt saved before lost acknowledgement")
        let recovered = try await Codex(folder: project, rpc: endpoint).recover(pending)
        try reopened.save(recovered)
        try require(try reopened.jobs().count == 1 && recovered.stage == .finished && recovered.result == "Agenda",
                    "R03 original turn recovered after disconnection")
        try require(endpoint.requests.filter { $0 == "turn/start" }.count == 1, "R03 no resubmission")

        let followUp = Codex(folder: project, rpc: endpoint)
        let second = Job(project: project.path, assistant: .codex, stage: .sending,
                         request: "More", conversation: recovered.chatID)
        guard let settings = try await followUp.prepare(resuming: recovered).profile else {
            throw Failure.unmet("R19 missing session")
        }
        var receipt = second
        do {
            try await followUp.submit(second, text: "More", expected: settings) { job, _ in receipt = job }
            throw Failure.unmet("R19 unexpected acknowledgement")
        } catch DashboardError.noReply {}
        let unknown = try await Codex(folder: project, rpc: endpoint).recover(receipt)
        try require(endpoint.requests.filter { $0 == "thread/resume" }.count == 1 &&
                    endpoint.requests.filter { $0 == "turn/start" }.count == 2 &&
                    unknown.result == nil && unknown.turn == nil,
                    "R19 a lost follow-up receipt cannot match the preceding reply")
    }
}
