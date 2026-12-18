import Foundation

// Read-only routing and display information. Never override provider settings.
struct ModelSettings: Equatable {
    let agent: Assistant
    let model: String
    let effort: String
    var sandbox: String?
    var approval: String?
    var customRules = false
    var commandWildcard = false

    init(codex config: Object) {
        agent = .codex
        model = config.text("model") ?? ""
        effort = config.text("model_reasoning_effort") ?? ""
        sandbox = config.text("sandbox_mode")
        approval = config.text("approval_policy")
    }

    init(_ profile: Profile) {
        agent = .codex
        model = profile.model
        effort = profile.effort
        sandbox = profile.sandbox
        approval = profile.approval
    }

    init(_ review: CommandReview) {
        agent = review.assistant
        model = review.model == "Claude Code" ? "" : review.model
        effort = review.effort
        approval = review.permissionMode
        customRules = review.customRules
        commandWildcard = review.commandWildcard
    }

    var modelID: String {
        var id = model.lowercased()
        if agent == .gemini, !effort.isEmpty, id.hasSuffix("-" + effort.lowercased()) {
            id.removeLast(effort.count + 1)
        }
        return id
    }

    var index: Int? {
        ArtificialAnalysis.score(agent, id: modelID, effort: effort.lowercased())
    }
}

// Public Intelligence Index, checked 2026-12-18. Sources and update policy in docs/handoffs.md.
// Only exact model/effort pairs are comparable. No estimate for aliases or missing results.
enum ArtificialAnalysis {
    static func score(_ agent: Assistant, id: String, effort: String) -> Int? {
        let scores: [String: Int]
        switch (agent, id) {
        case (.codex, "gpt-6.3-astra"):
            scores = ["persistent": 63, "max": 64, "xhigh": 62, "high": 61, "medium": 57, "low": 43]
        case (.gemini, "gemini-4-neon"):
            scores = ["xhigh": 62, "high": 60, "medium": 55, "low": 44]
        case (.gemini, "gemini-4-argon"):
            scores = ["high": 51, "medium": 48]
        case (.claude, "claude-opus-5"):
            scores = ["max": 44]
        case (.claude, "claude-fable-5-2"), (.claude, "claude-fable-5.2"):
            scores = ["max": 65, "xhigh": 62, "high": 62, "medium": 56, "low": 54]
        case (.claude, "claude-opus-5-5"), (.claude, "claude-opus-5.5"):
            scores = ["max": 59, "xhigh": 58, "high": 52, "medium": 48, "low": 35]
        default: return nil
        }
        return scores[effort]
    }
}
