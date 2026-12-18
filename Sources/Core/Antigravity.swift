import Foundation

@MainActor enum Antigravity {
    // Resolve the session before sending the approved message. A load must never start a new turn.
    static func open(_ rpc: RPC, folder: URL, existing: String?, expected: CommandReview?,
                     restoreDefault: Bool = false, onUpdate: (Object) -> Void = { _ in }) async throws -> String {
        func call(_ id: Int, _ method: String, _ params: Object) async throws -> Object {
            rpc.setTimeout(35)
            defer { rpc.clearTimeout() }
            try rpc.write(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
            while true {
                let frame = try await rpc.event()
                if let method = frame.text("method") {
                    if let key = frame["id"] {
                        try rpc.write(["jsonrpc": "2.0", "id": key, "error": ["code": -32601, "message": "Unsupported"]])
                    } else if method == "session/update", let existing, frame.object("params").text("sessionId") == existing {
                        onUpdate(frame.object("params").object("update"))
                    }
                    continue
                }
                guard frame["id"] as? Int == id, let result = frame["result"] as? Object else { throw DashboardError.noReply }
                return result
            }
        }
        let hello = try await call(1, "initialize", ["protocolVersion": 1, "clientCapabilities": Object(),
                                                      "clientInfo": ["name": "assistant_dashboard", "version": "0.1"]])
        guard hello["protocolVersion"] as? Int == 1 else { throw DashboardError.changed }
        var params: Object = ["cwd": folder.path, "mcpServers": []]
        if let existing {
            guard UUID(uuidString: existing) != nil, hello.object("agentCapabilities")["loadSession"] as? Bool == true
            else { throw DashboardError.blocked }
            params["sessionId"] = existing
        }
        let response = try await call(2, existing == nil ? "session/new" : "session/load", params)
        guard let session = response.text("sessionId") ?? existing, UUID(uuidString: session) != nil,
              existing == nil || session == existing else { throw DashboardError.changed }
        if let expected, expected.choice != nil || restoreDefault {
            // The ACP server may ignore configOptions on session/new. Check its effective values before prompting.
            var options = response.objects("configOptions")
            let desired = [("model", ModelSettings(expected).modelID), ("thought_level", expected.effort)]
            for (index, pair) in desired.enumerated() where !pair.1.isEmpty {
                let (id, value) = pair
                guard let option = options.first(where: { $0.text("id") == id }) else { throw DashboardError.changed }
                if option.text("currentValue") == value { continue }
                guard option.objects("options").contains(where: { $0.text("value") == value }) else {
                    throw DashboardError.changed
                }
                let result = try await call(6 + index, "session/set_config_option",
                                            ["sessionId": session, "configId": id, "value": value])
                options = result.objects("configOptions")
            }
            for (id, value) in desired where !value.isEmpty {
                guard options.first(where: { $0.text("id") == id })?.text("currentValue") == value else {
                    throw DashboardError.changed
                }
            }
        } else if let expected {
            guard response.object("models").text("currentModelId") == expected.model else { throw DashboardError.changed }
            if let level = response.objects("configOptions").first(where: { $0.text("id") == "thought_level" }),
               !expected.effort.isEmpty, level.text("currentValue") != expected.effort { throw DashboardError.changed }
        }
        return session
    }
}
