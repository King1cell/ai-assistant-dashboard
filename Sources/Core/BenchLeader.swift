import Foundation

// One read-only MCP query per public model and effort. Never forward an arbitrary local alias.
struct BenchLeaderProfile: Codable {
    let checked: Date
    let published: String
    let version: String
    let scores: [String: Double]

    static func key(for settings: ModelSettings) -> String? {
        let pattern: String
        switch settings.agent {
        case .codex: pattern = #"^gpt-[0-9]+([.-][0-9]+)?(-(astra|sol|terra|luna|mini|nano|codex|pro))*$"#
        case .claude: pattern = #"^claude-(opus|sonnet|fable|haiku)-[0-9]+([.-][0-9]+)?(-[0-9]{8})?$"#
        case .gemini: pattern = #"^gemini-[0-9]+([.-][0-9]+)?-(neon|carbon|hydrogen|argon|pro|flash|flash-lite)$"#
        default: return nil
        }
        guard settings.modelID.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return BenchmarkBoard.key(settings.modelID, effort: settings.effort)
    }

    static func request(for key: String) throws -> URLRequest {
        let parts = key.split(separator: "@").map(String.init)
        guard parts.count == 2, BenchmarkBoard.key(parts[0], effort: parts[1]) == key else { throw DashboardError.blocked }
        var request = URLRequest(url: BenchmarkSource.benchLeader.link)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        let args: Object = ["model": parts[0], "effort": parts[1], "results_limit": 1]
        let params: Object = ["name": "get_model", "arguments": args]
        request.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": params])
        return request
    }

    static func read(_ bytes: Data, for key: String) throws -> Self {
        guard let envelope = try JSONSerialization.jsonObject(with: bytes) as? Object,
              envelope.text("jsonrpc") == "2.0", envelope["id"] as? Int == 1, envelope["error"] == nil,
              let result = envelope["result"] as? Object, result["isError"] as? Bool != true else { throw DashboardError.noReply }
        let body = result.object("structuredContent")
        let config = body.object("configuration")
        guard let date = body.text("as_of"), let version = body.text("index_version"),
              let model = body.text("model_id"), config.text("model_id") == model,
              let effort = config.text("effort"), BenchmarkBoard.key(model, effort: effort) == key,
              config.text("configuration_id") == key, let categories = config["categories"] as? [Object] else {
            throw DashboardError.noReply
        }
        var scores = [String: Double]()
        for row in categories {
            guard let category = row.text("category"), let score = row["score"] as? Double,
                  (0...100).contains(score), let count = row["results"] as? Int, count > 0 else { continue }
            scores[category] = score
        }
        return Self(checked: Date(), published: date, version: version, scores: scores)
    }
}

extension WorkKind {
    var metric: String? {
        switch self {
        case .coding, .agentic, .reasoning, .knowledge: rawValue
        case .longContext: "long_context"
        default: nil
        }
    }
}
