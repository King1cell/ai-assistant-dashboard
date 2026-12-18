import Foundation

extension DemoChecks {
    static func verifySubscriptionOnly() throws {
        func blocked(_ action: () throws -> Void) throws -> Bool {
            do {
                try action()
                return false
            } catch is SubscriptionIssue { return true }
        }

        let active: Object = ["ordinaryUsageAllowed": true]
        let plan: Object = ["type": "chatgpt", "planType": "plus"]
        try require(try blocked { _ = try PlanAccess.codex(account: ["type": "apiKey"], config: [:], quota: active) } &&
                    blocked { _ = try PlanAccess.codex(account: plan, config: ["model_provider": "other"], quota: active) },
                    "R02 Codex rejects API authentication and alternate providers")
        try require(try blocked { _ = try PlanAccess.codex(account: plan, config: [:], quota: [:]) } &&
                    blocked { _ = try PlanAccess.codex(account: plan, config: [:], quota: ["ordinaryUsageAllowed": false]) },
                    "R02 Codex holds when plan allowance is unknown or exhausted")

        let console: Object = ["loggedIn": true, "authMethod": "console", "apiProvider": "firstParty"]
        try require(try blocked { _ = try PlanAccess.claude(console) } &&
                    blocked { try PlanAccess.checkClaudeSettings(["apiKeyHelper": "configured"]) } &&
                    blocked { try PlanAccess.checkClaudeSettings(["env": ["CLAUDE_CODE_USE_BEDROCK": "1"]]) },
                    "R02 Claude rejects Console, key helpers and cloud billing")

        try require(try blocked { try PlanAccess.checkAntigravitySettings(["modelProvider": "gemini"]) } &&
                    blocked { try PlanAccess.googleLogin("Gemini API key") } &&
                    blocked { try PlanAccess.checkGeminiQuota([]) } &&
                    blocked { try PlanAccess.checkGeminiQuota([Limit(assistant: .gemini, minutes: 300, remaining: 0)]) },
                    "R08 Gemini rejects API billing and unavailable Antigravity allowance")
        let variables: [(Assistant, String)] = [(.codex, "OPENAI_API_KEY"), (.claude, "ANTHROPIC_API_KEY"),
                                                 (.gemini, "GEMINI_API_KEY")]
        try require(try variables.allSatisfy { agent, variable in
            try blocked { try PlanAccess.checkEnvironment(agent, [variable: "configured"]) }
        }, "R02 no API key fallback from the launch environment")
    }
}
