import Foundation

// Effective execution settings and access policy for a participant.
struct ModelSettings: Equatable {
    let agent: Assistant
    var model: String
    var effort: String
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
        ModelChoice(agent: agent, model: model.lowercased(), effort: effort.lowercased()).base
    }
}
