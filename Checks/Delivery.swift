import Foundation

// Scripted provider boundary. No subprocess, network, account or user settings.
@MainActor private final class DroppedConnection: CodexTransport {
    let folder: URL
    let thread = UUID().uuidString
    var model = "example"
    var requests = [String]()
    init(_ folder: URL) { self.folder = folder }
    func initialize() async throws {}
    func close() {}
    func setTimeout(_ seconds: Int) {}
    var events = [Object]()
    var replies = [Object]()
    func write(_ frame: Object) throws { replies.append(frame) }
    func event() async throws -> Object {
        guard !events.isEmpty else { throw DashboardError.noReply }
        return events.removeFirst()
    }

    func request(_ method: String, _ params: Object) async throws -> Object {
        requests.append(method)
        switch method {
        case "account/read": return ["account": ["type": "chatgpt", "planType": "plus"]]
        case "account/rateLimits/read": return ["ordinaryUsageAllowed": true]
        case "config/read": return ["config": ["model": model]]
        case "thread/start", "thread/resume":
            let turns = method == "thread/start" ? [] : [["id": "example-turn"]]
            return ["thread": ["id": thread, "cwd": folder.path, "turns": turns], "model": model, "reasoningEffort": "high",
                    "cwd": folder.path, "modelProvider": "openai", "approvalPolicy": "on-request",
                    "sandbox": ["type": "readOnly"]]
        case "turn/start":
            guard !events.isEmpty else { throw DashboardError.noReply }
            return ["turn": ["id": "example-turn"]]
        case "thread/read":
            let item: Object = ["type": "agentMessage", "text": "Agenda"]
            let turn: Object = ["id": "example-turn", "status": "completed", "items": [item]]
            return ["thread": ["id": thread, "cwd": folder.path, "turns": [turn]]]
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
        try await verifyStop(project: project)
    }

    @MainActor private static func verifyStop(project: URL) async throws {
        let provider = DroppedConnection(project)
        let client = Codex(folder: project, rpc: provider)
        let proposal = Job(project: project.path, assistant: .codex, stage: .sending, request: "Review")
        guard let profile = try await client.prepare().profile else { throw Failure.unmet("R07 missing profile") }
        let action: Object = ["threadId": provider.thread, "turnId": "example-turn", "command": "example"]
        let interrupted: Object = ["threadId": provider.thread, "turn": ["id": "example-turn", "status": "interrupted"]]
        provider.events = [
            ["method": "item/commandExecution/requestApproval", "id": 1, "params": action],
            ["method": "turn/completed", "params": interrupted]
        ]
        var record = proposal
        try await client.submit(proposal, text: "Review", expected: profile) { job, permission in
            record = job
            if permission != nil {
                try require(job.stage == .approval && provider.replies.isEmpty, "R07 wait for tool approval")
                try client.respond(allow: false)
                try client.stop()
            }
        }
        try require(provider.replies.count == 2 &&
                    provider.replies[0].object("result").text("decision") == "decline" &&
                    provider.replies[1].text("method") == "turn/interrupt" &&
                    record.stage == .stopped && provider.requests.filter { $0 == "turn/start" }.count == 1,
                    "R07 decline and confirmed stop without retry")
        var pending = record
        pending.stage = .stopping
        pending.lostContact()
        try require(pending.stage == .stopUnconfirmed && !pending.canContinue,
                    "R07 no stop confirmation after connection loss")
        let chat = Conversation(id: record.chatID, project: record.project, turns: [record])
        try require(chat.previousSession(for: .codex)?.thread == record.thread && record.result == nil,
                    "R07 interrupted session can resume without reusing an answer")
    }
}
