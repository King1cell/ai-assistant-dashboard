import Foundation

// One local stdio process per caller and project. No tool can choose its caller or change its scope.
@MainActor final class MCP {
    let relay: Relay
    let caller: Assistant
    private var supportsReview = false
    private var pending = [Object]()

    init(relay: Relay, caller: Assistant) {
        self.relay = relay
        self.caller = caller
    }

    // Only the client's elicitation response can authorize a submission. There is no approval tool.
    private func review(_ text: String, _ recipients: [String]) throws -> RelayDecision {
        guard supportsReview else { throw DashboardError.blocked }
        let key = UUID().uuidString
        let connect = try relay.sessionScoped && !relay.store.workspace().includes(relay.folder)
        let message = """
        \(caller.id) · \(relay.folder)\(connect ? " (새 프로젝트 · 기존 대화 관찰 끔)" : "")
        \(recipients.joined(separator: "\n"))

        아래 원문을 각 대상에 한 번씩 보낼까요? 기존 도구 권한과 구독 한도가 적용됩니다.

        \(text)
        """
        let field: Object = ["type": "boolean", "title": "이 요청만 승인", "default": false]
        let schema: Object = ["type": "object", "properties": ["confirm": field], "required": ["confirm"]]
        let params: Object = ["message": message, "requestedSchema": schema]
        try Relay.emit(["jsonrpc": "2.0", "id": key, "method": "elicitation/create", "params": params])
        while let line = readLine() {
            guard line.utf8.count <= 524288, let frame = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? Object,
                  frame.text("jsonrpc") == "2.0" else { return .declined }
            if frame.text("method") == "notifications/cancelled" { return .declined }
            if frame["method"] == nil, frame.text("id") == key {
                let result = frame.object("result")
                guard frame["error"] == nil, result.text("action") == "accept",
                      let confirmed = result.object("content")["confirm"] as? NSNumber,
                      CFGetTypeID(confirmed) == CFBooleanGetTypeID(), confirmed.boolValue else { return .declined }
                return .approved
            }
            if frame.text("method") == "ping", let id = frame["id"] {
                try Relay.emit(["jsonrpc": "2.0", "id": id, "result": Object()])
            } else if frame["method"] != nil, frame["id"] != nil {
                guard pending.count < 16 else { return .declined }
                pending.append(frame)
            }
        }
        return .declined
    }

    private enum Tool: String, CaseIterable {
        case doctor, targets, suggest, dispatch, batch, status, usage, result, cancel

        var description: String {
            switch self {
            case .doctor: "Check project connection and installed routes. No model call."
            case .targets: "List model IDs and connected personal assistant names for explicitly named recipients."
            case .batch: "Propose the same task to 1–3 explicitly named targets from dashboard_targets. Use provider:model@effort, dots or muse. Personal messages enter existing chats. Requires explicit user selection."
            case .suggest: "Preview one eligible worker, benchmark and remaining quota without submitting."
            case .dispatch: "Register the exact task once. Auto-select another worker. Never change its UUID on timeout."
            case .status: "Read progress and selected model only. No result text."
            case .usage: "Read reported worker tokens and separate observed auxiliary calls. Null means unknown."
            case .result: "Wait up to 40 seconds and return result text and usage if finished. Pending means keep the same ID."
            case .cancel: "Withdraw a pending proposal only. Active tasks require the desktop stop control."
            }
        }

        var properties: Object {
            var fields = Object()
            if self != .doctor && self != .targets && self != .suggest {
                fields["id"] = ["type": "string", "format": "uuid", "description": "Stable UUID of this request"]
            }
            if self == .suggest || self == .dispatch || self == .batch {
                fields["task"] = ["type": "string", "minLength": 1, "maxLength": 32768]
            }
            if self == .batch {
                fields["targets"] = ["type": "array", "items": ["type": "string"], "uniqueItems": true,
                                     "minItems": 1, "maxItems": 3] as Object
            }
            return fields
        }

        var definition: Object {
            let schema: Object = ["type": "object", "properties": properties, "required": properties.keys.sorted(),
                                  "additionalProperties": false]
            return ["name": "dashboard_" + rawValue, "description": description, "inputSchema": schema,
                    "annotations": ["readOnlyHint": self != .dispatch && self != .batch && self != .cancel,
                                    "destructiveHint": self == .cancel, "idempotentHint": true,
                                    "openWorldHint": self == .dispatch || self == .batch || self == .suggest || self == .targets]]
        }
    }

    private func call(_ params: Object) async throws -> Object {
        guard let tool = Tool.allCases.first(where: { "dashboard_" + $0.rawValue == params.text("name") }) else {
            throw DashboardError.blocked
        }
        guard ProcessInfo.processInfo.environment["DASHBOARD_CHILD"] == nil else { throw DashboardError.blocked }
        let args = params.object("arguments")
        guard Set(args.keys) == Set(tool.properties.keys) else { throw DashboardError.blocked }
        if tool == .targets { return try await relay.targets(for: caller) }
        if tool == .doctor {
            var info = try relay.doctor()
            info["caller"] = caller.id
            info["approval"] = supportsReview ? "client_form" : "unavailable"
            return info
        }
        if !supportsReview && (tool == .dispatch || tool == .batch) {
            return ["state": "stopped", "submitted": false, "reason": "main_confirmation_unavailable",
                    "next": "do_not_resend"]
        }
        if tool == .suggest, let text = args.text("task") {
            return try await relay.automatic(text, caller: caller, id: nil)
        }
        guard let key = args.text("id"), let id = UUID(uuidString: key) else { throw DashboardError.blocked }
        if tool == .batch {
            guard let text = args.text("task"), let targets = args["targets"] as? [String] else { throw DashboardError.blocked }
            return try await relay.batch(text, caller: caller, id: id, targets: targets, review: review)
        }
        if tool == .dispatch {
            guard let text = args.text("task") else { throw DashboardError.blocked }
            return try await relay.automatic(text, caller: caller, id: id, review: review)
        }
        return try await relay.query(tool == .status ? "progress" : tool.rawValue,
                                     id: id, caller: caller, seconds: tool == .result ? 40 : 0)
    }

    func listen() async throws {
        var initialized = false
        while true {
            let frame: Object
            if !pending.isEmpty { frame = pending.removeFirst() }
            else {
                guard let line = readLine() else { return }
                guard line.utf8.count <= 524288 else { throw DashboardError.blocked }
                guard let input = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? Object else {
                    try Relay.emit(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"] as Object])
                    continue
                }
                frame = input
            }
            guard let id = frame["id"] else { continue }
            var response: Object = ["jsonrpc": "2.0", "id": id]
            let params = frame.object("params")
            switch frame.text("method") {
            case _ where frame.text("jsonrpc") != "2.0" || !(id is String || id is Int):
                response["error"] = ["code": -32600, "message": "Invalid request"] as Object
            case "initialize" where !initialized:
                let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
                let version = params.text("protocolVersion") ?? ""
                response["result"] = ["protocolVersion": versions.contains(version) ? version : versions[0],
                                      "capabilities": ["tools": ["listChanged": false]],
                                      "serverInfo": ["name": "assistant-dashboard", "version": "3.0.0"]] as Object
                if let options = params.object("capabilities")["elicitation"] as? Object {
                    supportsReview = options.isEmpty || options["form"] is Object
                }
                initialized = true
            case "ping": response["result"] = Object()
            case "tools/list" where initialized:
                let tools = ProcessInfo.processInfo.environment["DASHBOARD_CHILD"] == nil ? Tool.allCases : []
                response["result"] = ["tools": tools.map(\.definition)]
            case "tools/call" where initialized:
                do {
                    let value = try await call(params)
                    let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
                    response["result"] = ["content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]],
                                          "isError": false] as Object
                } catch {
                    response["result"] = ["content": [["type": "text", "text": Relay.message(error)]], "isError": true] as Object
                }
            default: response["error"] = ["code": -32601, "message": "Method not found"] as Object
            }
            try Relay.emit(response)
        }
    }
}
