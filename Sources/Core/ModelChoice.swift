import Foundation

// A choice is scoped to one execution. Gemini exposes each level as a model ID.
struct ModelChoice: Codable, Equatable {
    static let levels = ["none", "minimal", "low", "medium", "high", "xhigh", "max", "ultra", "persistent"]
    let agent: Assistant
    let model: String
    let effort: String

    var base: String {
        if agent == .gemini, !effort.isEmpty, model.hasSuffix("-" + effort) {
            return String(model.dropLast(effort.count + 1))
        }
        return model
    }

    var scoreKey: String? { BenchmarkBoard.key(base, effort: effort) }

    func validate(for assistant: Assistant) throws {
        guard agent == assistant, !agent.personal, model.utf8.count <= 100,
              model.range(of: #"^[a-z0-9][a-z0-9.-]+$"#, options: .regularExpression) != nil,
              effort.isEmpty || Self.levels.contains(effort) else { throw DashboardError.changed }
        switch agent {
        case .codex where model.hasPrefix("gpt-") || model.hasPrefix("o"): return
        case .claude where model.hasPrefix("claude-"): return
        case .gemini where model.hasPrefix("gemini-") && (effort.isEmpty || base != model): return
        default: throw DashboardError.changed
        }
    }
}

struct ModelOption: Identifiable, Equatable {
    let agent: Assistant
    let base: String
    let name: String
    let efforts: [String]
    let preferred: String
    var id: String { agent.id + "/" + base }

    func selection(_ level: String) -> ModelChoice {
        let model = agent == .gemini && !level.isEmpty ? base + "-" + level : base
        return ModelChoice(agent: agent, model: model, effort: level)
    }

    var configurations: [ModelChoice] { efforts.map(selection) }

    func available(with limits: [Limit]) -> [ModelChoice] {
        configurations.filter { (Limit.allowance(limits, model: $0.model) ?? 0) > 0 }
    }

    func supports(_ choice: ModelChoice) -> Bool {
        agent == choice.agent && base == choice.base &&
            (efforts.isEmpty ? choice.effort.isEmpty : efforts.contains(choice.effort))
    }

    // Query only catalogs, never send a user turn. Avoid inspecting unconnected providers.
    @MainActor static func load(_ agent: Assistant, folder: URL) async throws -> [Self] {
        try PlanAccess.checkEnvironment(agent)
        if agent == .codex {
            let rpc = try RPC(folder: folder)
            defer { rpc.close() }
            try await rpc.initialize()
            let result = try await rpc.request("model/list", ["includeHidden": false])
            return result.objects("data").compactMap { row in
                guard let model = row.text("model") else { return nil }
                let levels = row.objects("supportedReasoningEfforts").compactMap { $0.text("reasoningEffort") }
                let name = (row.text("displayName") ?? model).replacingOccurrences(
                    of: #"(?<=[0-9])-(?=[A-Za-z])"#, with: " ", options: .regularExpression)
                return Self(agent: agent, base: model, name: name,
                            efforts: ModelChoice.levels.filter(levels.contains), preferred: row.text("defaultReasoningEffort") ?? "")
            }
        }
        return try await Task.detached {
            if agent == .claude, let url = LocalTool.claude {
                let args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                            "--no-session-persistence", "--tools", "", "--safe-mode", "--max-turns", "0", "--strict-mcp-config"]
                let initFrame = #"{"type":"control_request","request_id":"catalog","request":{"subtype":"initialize"}}"#
                let result = try CommandReview.run(url, args, at: folder, input: Data((initFrame + "\n").utf8))
                for line in result.data.split(separator: 10) {
                    guard let frame = try? JSONSerialization.jsonObject(with: line) as? Object,
                          frame.text("type") == "control_response", frame.object("response").text("request_id") == "catalog" else { continue }
                    return frame.object("response").object("response").objects("models").compactMap { row in
                        guard let value = row.text("value"), value != "default", let name = row.text("displayName") else { return nil }
                        let version = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
                        let model = value.hasPrefix("claude-") ? value : "claude-" + version
                        let levels = row["supportedEffortLevels"] as? [String] ?? []
                        return Self(agent: agent, base: model, name: name,
                                    efforts: ModelChoice.levels.filter(levels.contains), preferred: "high")
                    }
                }
            }
            if agent == .gemini, let url = LocalTool.antigravity {
                let result = try CommandReview.run(url, ["models"], at: folder)
                guard result.status == 0 else { throw DashboardError.connection }
                var items = [Self]()
                for line in String(decoding: result.data, as: UTF8.self).split(whereSeparator: \.isNewline) {
                    let fields = line.split(separator: "\t")
                    guard fields.count == 2, fields[0].hasPrefix("gemini-") else { continue }
                    let id = String(fields[0])
                    let level = ModelChoice.levels.first { id.hasSuffix("-" + $0) } ?? ""
                    let base = ModelChoice(agent: agent, model: id, effort: level).base
                    let title = String(fields[1])
                    let name = level.isEmpty ? title : title.components(separatedBy: " (")[0]
                    let index = items.firstIndex { $0.base == base }
                    let levels = (index.map { items[$0].efforts } ?? []) + [level]
                    let option = Self(agent: agent, base: base, name: name,
                                      efforts: ModelChoice.levels.filter(levels.contains), preferred: "high")
                    if let index { items[index] = option } else { items.append(option) }
                }
                return items
            }
            throw DashboardError.connection
        }.value
    }
}
