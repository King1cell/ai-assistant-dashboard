import Foundation

typealias Object = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func object(_ key: String) -> Object { self[key] as? Object ?? [:] }
    func text(_ key: String) -> String? { self[key] as? String }
    func objects(_ key: String) -> [Object] { self[key] as? [Object] ?? [] }
}

enum LocalTool {
    static var codex: URL? {
        let fm = FileManager.default
        let locations = ["/Applications", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        for base in locations {
            for app in ["ChatGPT", "Codex"] {
                for file in ["codex-cli/bin/codex", "codex"] {
                    let path = "\(base)/\(app).app/Contents/Resources/\(file)"
                    if fm.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
                }
            }
        }
        return nil
    }

    static var egoBrowser: URL? { binary("ego-browser") }
    static var claude: URL? { binary("claude") }
    static var antigravity: URL? { binary("agy") }

    private static func binary(_ name: String) -> URL? {
        let fm = FileManager.default
        return [fm.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/\(name)"),
                URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"), URL(fileURLWithPath: "/usr/local/bin/\(name)")]
            .first { fm.isExecutableFile(atPath: $0.path) }
    }

    static func process(_ url: URL, _ args: [String], folder: URL, skipObsidianSummary: Bool = false) -> Process {
        let p = Process()
        p.executableURL = url
        p.arguments = args
        p.currentDirectoryURL = folder
        p.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["DASHBOARD_CHILD"] = "1"
        // Cooperating SessionEnd loggers honor this guard before starting a second model.
        if skipObsidianSummary { env["OBSIDIAN_LOG_HOOK"] = "1" }
        env["PATH"] = ["/usr/bin:/bin:/usr/sbin:/sbin", "/opt/homebrew/bin:/usr/local/bin",
                       FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin",
                       env["PATH"] ?? "/usr/bin"].joined(separator: ":")
        p.environment = env
        return p
    }
}

struct Limit: Identifiable, Equatable {
    var assistant: Assistant
    var minutes: Int
    var remaining: Int
    var resets: Date?
    var scope: String?
    var id: String { "\(assistant.id)-\(minutes)" + (scope.map { "-" + $0 } ?? "") }

    // A quota window can appear in both the default and model-group responses.
    // Conflicting reports cannot establish an available balance. Keep an explicit exhaustion signal.
    static func distinct(_ limits: [Limit]) -> [Limit] {
        let windows = Dictionary(grouping: limits, by: \.id)
        return windows.values.compactMap { group in
            if let empty = group.first(where: { $0.remaining == 0 && ($0.resets ?? .distantFuture) > Date() }) {
                return empty
            }
            guard let first = group.first, group.allSatisfy({ $0 == first }) else { return nil }
            return first
        }.sorted { ($0.minutes, $0.scope ?? "") < ($1.minutes, $1.scope ?? "") }
    }

    static func codex(_ data: Object) -> [Limit] {
        let primary = data.object("rateLimits")
        let shared = data.object("rateLimitsByLimitId").object(primary.text("limitId") ?? "codex")
        let windows = [primary, shared].flatMap { limits in
            ["primary", "secondary"].map { limits.object($0) }
        }
        return distinct(windows.compactMap { window in
            guard let used = window["usedPercent"] as? Int, (0...100).contains(used),
                  let minutes = window["windowDurationMins"] as? Int else { return nil }
            return Limit(assistant: .codex, minutes: minutes, remaining: 100 - used,
                         resets: (window["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:)))
        })
    }

    static func gemini(folder: URL) throws -> [Limit] {
        guard let url = LocalTool.antigravity else { throw DashboardError.connection }
        let p = LocalTool.process(url, ["usage", "--json"], folder: folder)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardInput = FileHandle.nullDevice
        try p.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 12) { if p.isRunning { p.terminate() } }
        let bytes = try pipe.fileHandleForReading.readToEnd() ?? Data()
        p.waitUntilExit()
        guard p.terminationStatus == 0, let result = try JSONSerialization.jsonObject(with: bytes) as? Object,
              result.object("command").text("name") == "usage", result["num_turns"] as? Int == 0,
              let group = result.object("command").object("data").objects("groups")
                .first(where: { $0.text("name") == "Gemini Models" }) else { throw DashboardError.connection }
        return distinct(group.objects("buckets").compactMap { bucket in
            guard let fraction = bucket["remaining_fraction"] as? Double, (0...1).contains(fraction),
                  let id = bucket.text("id") else { return nil }
            let minutes = id.contains("weekly") ? 10080 : id.contains("5h") || bucket.text("name") == "Five Hour Limit Remaining" ? 300 : 0
            guard minutes > 0 else { return nil }
            return Limit(assistant: .gemini, minutes: minutes, remaining: Int((fraction * 100).rounded()),
                         resets: bucket.text("reset_time").flatMap { ISO8601DateFormatter().date(from: $0) })
        })
    }
}
