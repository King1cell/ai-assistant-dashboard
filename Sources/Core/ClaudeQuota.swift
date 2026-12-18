import Foundation

extension Limit {
    // Claude Code emits the structured report before the zero-turn command receipt.
    // Ignore human-readable output and never infer a balance from token counts.
    static func claude(_ data: Data) -> [Limit] {
        var report: Object?
        var receipt: Object?
        for line in data.split(separator: 10) {
            guard let frame = try? JSONSerialization.jsonObject(with: line) as? Object else { return [] }
            switch frame.text("type") {
            case "assistant":
                guard report == nil, let value = frame["usage_report"] as? Object else { return [] }
                report = value
            case "result": receipt = frame
            default: continue
            }
        }
        guard let receipt, receipt.text("local_command") == "usage", receipt.text("subtype") == "success",
              receipt["is_error"] as? Bool == false, receipt["num_turns"] as? Int == 0,
              receipt["total_cost_usd"] as? Double == 0, receipt.object("modelUsage").isEmpty,
              let report, report.object("session").object("model_usage").isEmpty else { return [] }
        let fields = ["input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"]
        let usage = receipt.object("usage")
        guard fields.allSatisfy({ usage[$0] as? Int == 0 }) else { return [] }
        let dates = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return distinct(report.object("rate_limits").objects("limits").compactMap { row in
            guard let percent = row["percent"] as? NSNumber, CFGetTypeID(percent) != CFBooleanGetTypeID(),
                  let used = percent as? Int, (0...100).contains(used) else { return nil }
            let minutes: Int
            var scope: String?
            switch row.text("kind") {
            case "session": minutes = 300
            case "weekly_all": minutes = 10080
            case "weekly_scoped":
                minutes = 10080
                let labels = ["model", "surface"].compactMap { row.object("scope").object($0).text("display_name") }
                let name = labels.joined(separator: " · ").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                scope = name
            default: return nil
            }
            var resets: Date?
            if let raw = row.text("resets_at") {
                guard let date = dates.date(from: raw) ?? fractional.date(from: raw), date > Date() else { return nil }
                resets = date
            }
            return Limit(assistant: .claude, minutes: minutes, remaining: 100 - used, resets: resets, scope: scope)
        })
    }
}
