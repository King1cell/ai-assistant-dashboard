import Foundation

// Read-only public configuration lookups. Never forward an arbitrary local alias.
struct BenchLeaderProfile: Codable {
    let checked: Date
    let published: String
    let version: String
    let scores: [String: Double]

    static func key(for choice: ModelChoice) -> String? {
        let pattern: String
        switch choice.agent {
        case .codex: pattern = #"^gpt-[0-9]+([.-][0-9]+)?(-(astra|sol|terra|luna|mini|nano|codex|pro))*$"#
        case .claude: pattern = #"^claude-(opus|sonnet|fable|haiku)-[0-9]+([.-][0-9]+)?(-[0-9]{8})?$"#
        case .gemini: pattern = #"^gemini-[0-9]+([.-][0-9]+)?-(neon|carbon|hydrogen|argon|pro|flash|flash-lite)$"#
        default: return nil
        }
        guard choice.base.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return choice.scoreKey
    }

    static func search(_ query: String) throws -> URLRequest {
        try request("search_models", ["query": query, "limit": 25])
    }

    static func configurations(_ bytes: Data, query: String) throws -> (keys: Set<String>, truncated: Bool) {
        let body = try result(bytes)
        guard body.text("query") == query, let rows = body["matches"] as? [Object],
              let count = body["total"] as? Int, count >= rows.count else { throw DashboardError.noReply }
        let keys = rows.flatMap { $0.objects("configurations").compactMap { $0.text("configuration_id") } }
        return (Set(keys), count > rows.count)
    }

    static func request(for key: String, pairedWith other: String?) throws -> URLRequest {
        func split(_ key: String) throws -> (String, String) {
            let parts = key.split(separator: "@").map(String.init)
            guard parts.count == 2, BenchmarkBoard.key(parts[0], effort: parts[1]) == key else { throw DashboardError.blocked }
            return (parts[0], parts[1])
        }
        let (model, effort) = try split(key)
        if let other {
            let (second, level) = try split(other)
            return try request("compare_models", ["model_a": model, "effort_a": effort, "model_b": second, "effort_b": level])
        }
        return try request("get_model", ["model": model, "effort": effort, "results_limit": 1])
    }

    private static func request(_ name: String, _ args: Object) throws -> URLRequest {
        var request = URLRequest(url: BenchmarkSource.benchLeader.link)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        let params: Object = ["name": name, "arguments": args]
        request.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": params])
        return request
    }

    private static func result(_ bytes: Data) throws -> Object {
        guard let envelope = try JSONSerialization.jsonObject(with: bytes) as? Object,
              envelope.text("jsonrpc") == "2.0", envelope["id"] as? Int == 1, envelope["error"] == nil,
              let result = envelope["result"] as? Object, result["isError"] as? Bool != true else { throw DashboardError.noReply }
        return result.object("structuredContent")
    }

    static func read(_ bytes: Data, for key: String, pairedWith other: String? = nil) throws -> [String: Self] {
        let body = try result(bytes)
        if let other {
            return [key: try profile(body, body.object("a"), key), other: try profile(body, body.object("b"), other)]
        }
        let config = body.object("configuration")
        guard body.text("model_id") == config.text("model_id") else { throw DashboardError.noReply }
        return [key: try profile(body, config, key)]
    }

    private static func profile(_ body: Object, _ config: Object, _ key: String) throws -> Self {
        guard let date = body.text("as_of"), let version = body.text("index_version"),
              let model = config.text("model_id"),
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
