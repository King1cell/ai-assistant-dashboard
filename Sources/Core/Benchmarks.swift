import Foundation

// Different publishers use different scales. Compare one board and one task at a time.
enum BenchmarkSource: String, Codable, CaseIterable {
    case benchLeader, search, webdev, text, vision, artificialAnalysis

    var title: String {
        switch self {
        case .artificialAnalysis: "Artificial Analysis Coding"
        case .benchLeader: "BenchLeader MCP"
        case .vision: "Arena Vision"
        case .search: "Arena Search"
        case .webdev: "Arena WebDev"
        case .text: "Arena Text"
        }
    }

    var link: URL {
        switch self {
        case .artificialAnalysis: URL(string: "https://artificialanalysis.ai/")!
        case .benchLeader: URL(string: "https://www.benchleader.com/mcp")!
        default: URL(string: "https://huggingface.co/datasets/lmarena-ai/leaderboard-dataset/viewer/\(rawValue)/latest")!
        }
    }

    func endpoint(page: Int) -> URL {
        switch self {
        case .artificialAnalysis:
            URL(string: "https://artificialanalysis.ai/api/v2/language/models/free?page=\(page)")!
        case .benchLeader: link
        default:
            URL(string: "https://datasets-server.huggingface.co/rows?dataset=lmarena-ai%2Fleaderboard-dataset&config=\(rawValue)&split=latest&offset=\((page - 1) * 100)&length=100")!
        }
    }
}

struct BenchmarkBoard: Codable {
    var checked = Date()
    var published: String?
    var scores = [String: Double]()

    // A successful free response can have no published coding scores.
    struct Coverage: Codable {
        var models = 0
        var missing = 0
        var numeric = 0
    }
    var coverage: Coverage?

    static func key(_ name: String, effort: String) -> String? {
        let level = effort.lowercased()
        guard ModelChoice.levels.contains(level) else { return nil }
        let id = name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
        guard ["gpt-", "claude-", "gemini-"].contains(where: id.hasPrefix), id.utf8.count <= 96 else { return nil }
        return id + "@" + level
    }

    // Keep only numeric scores and exact public model/effort IDs, never a raw API response.
    mutating func append(_ bytes: Data, source: BenchmarkSource, page: Int) throws -> Bool {
        guard let body = try JSONSerialization.jsonObject(with: bytes) as? Object else { throw DashboardError.noReply }
        func record(_ name: String?, _ value: Any?) {
            guard var name, let score = value as? Double, score.isFinite, (0...10000).contains(score) else { return }
            guard name.hasSuffix(")"), let start = name.range(of: " (", options: .backwards) else { return }
            let level = String(name[start.upperBound...].dropLast())
            name = String(name[..<start.lowerBound])
            guard let key = Self.key(name, effort: level) else { return }
            scores[key] = score
        }
        switch source {
        case .artificialAnalysis:
            let pagination = body.object("pagination")
            guard pagination["page"] as? Int == page, let more = pagination["has_more"] as? Bool,
                  let rows = body["data"] as? [Object], !rows.isEmpty else { throw DashboardError.noReply }
            var counts = coverage ?? Coverage()
            for row in rows {
                let value = row.object("evaluations")["artificial_analysis_coding_index"]
                counts.models += 1
                if value == nil || value is NSNull { counts.missing += 1 }
                if value is Double { counts.numeric += 1 }
                record(row.text("name"), value)
            }
            coverage = counts
            return more
        case .benchLeader: throw DashboardError.blocked
        default:
            let rows = body.objects("rows").map { $0.object("row") }
            guard let total = body["num_rows_total"] as? Int, let date = rows.first?.text("leaderboard_publish_date"),
                  published == nil || published == date else { throw DashboardError.noReply }
            published = date
            for row in rows where row.text("category") == "overall" {
                record(row.text("model_name"), row["rating"])
            }
            // The publisher orders the overall leaderboard before its subject-specific slices.
            return page * 100 < total && rows.last?.text("category") == "overall"
        }
    }
}

struct BenchmarkSet: Codable {
    var boards = [BenchmarkSource: BenchmarkBoard]()

    // Optional for caches created before per-configuration MCP lookups.
    var profiles: [String: BenchLeaderProfile]?

    var unpublished: [String: Date]?

    struct Match {
        let choice: ModelChoice
        let source: BenchmarkSource
        let score: Double
    }

    func ranked(_ kind: WorkKind, choices: [ModelChoice]) -> [Match] {
        let keyed = choices.compactMap { choice in choice.scoreKey.map { ($0, choice) } }
        let order = kind.priority(previous: nil)
        func comparable(_ source: BenchmarkSource, _ scores: [String: Double]) -> [Match] {
            let matches = keyed.compactMap { key, choice in
                scores[key].map { Match(choice: choice, source: source, score: $0) }
            }
            // Multiple effort levels of one model do not constitute two independent models.
            guard Set(matches.map { $0.choice.base }).count >= 2 else { return [] }
            func tie(_ item: Match) -> (Int, Int, String) {
                let c = item.choice
                return (order.firstIndex(of: c.agent) ?? order.count,
                        ModelChoice.levels.firstIndex(of: c.effort) ?? Int.max, c.model)
            }
            return matches.sorted { $0.score == $1.score ? tie($0) < tie($1) : $0.score > $1.score }
        }
        if let metric = kind.metric, let profiles {
            var releases = [String: [String: Double]]()
            for (key, _) in keyed {
                guard let profile = profiles[key], profile.checked.timeIntervalSinceNow > -7 * 86400,
                      let score = profile.scores[metric] else { continue }
                releases[profile.published + "/" + profile.version, default: [:]][key] = score
            }
            for release in releases.keys.sorted(by: >) {
                let matches = comparable(.benchLeader, releases[release] ?? [:])
                if !matches.isEmpty { return matches }
            }
        }
        let source: BenchmarkSource
        switch kind {
        case .coding: source = .artificialAnalysis
        case .research: source = .search
        case .design: source = .webdev
        case .writing: source = .text
        case .vision: source = .vision
        default: return []
        }
        guard let board = boards[source], board.checked.timeIntervalSinceNow > -7 * 86400 else { return [] }
        return comparable(source, board.scores)
    }
}
