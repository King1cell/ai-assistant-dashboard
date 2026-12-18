import Foundation

// A route is checked before review and again at submission. No credentials are imported.
enum SubscriptionIssue: Error, Equatable {
    case missing, signedOut, alternateBilling, unverified, exhausted
}

enum PlanAccess {
    static let agents: [Assistant] = [.codex, .claude, .gemini]

    static func checkEnvironment(_ agent: Assistant, _ values: [String: String] = ProcessInfo.processInfo.environment) throws {
        let conflicts: [String]
        switch agent {
        case .codex:
            conflicts = ["OPENAI_API_KEY", "CODEX_API_KEY", "OPENAI_BASE_URL", "CODEX_AUTH_TOKEN",
                         "OPENAI_API_BASE", "CODEX_ACCESS_TOKEN"]
        case .claude:
            conflicts = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL", "ANTHROPIC_PROFILE",
                         "CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_API_KEY_FD", "CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR",
                         "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
                         "CLAUDE_CODE_USE_MANTLE", "CLAUDE_CODE_USE_ANTHROPIC_AWS"]
        case .gemini:
            conflicts = ["GEMINI_API_KEY", "GOOGLE_API_KEY", "GOOGLE_GEMINI_BASE_URL", "GOOGLE_APPLICATION_CREDENTIALS",
                         "GOOGLE_GENAI_USE_VERTEXAI", "GOOGLE_CLOUD_PROJECT", "GOOGLE_CLOUD_QUOTA_PROJECT",
                         "ANTIGRAVITY_API_KEY", "AGY_API_KEY"]
        default: throw SubscriptionIssue.unverified
        }
        if conflicts.contains(where: { values[$0]?.isEmpty == false }) { throw SubscriptionIssue.alternateBilling }
    }

    static func codex(account: Object, config: Object, quota: Object) throws -> String {
        guard !account.isEmpty else { throw SubscriptionIssue.signedOut }
        guard account.text("type") == "chatgpt",
              (config.text("model_provider") ?? "openai") == "openai",
              config.object("model_providers")["openai"] == nil else { throw SubscriptionIssue.alternateBilling }
        if let endpoint = config.text("chatgpt_base_url") {
            guard let url = URL(string: endpoint), url.scheme == "https",
                  ["chatgpt.com", "chat.openai.com"].contains(url.host?.lowercased()) else {
                throw SubscriptionIssue.alternateBilling
            }
        }
        let plans = ["go":"Go", "plus":"Plus", "pro":"Pro", "prolite":"Pro Lite", "promax":"Pro Max",
                     "team":"Team", "business":"Business", "enterprise":"Enterprise", "edu":"Edu",
                     "edu_plus":"Edu Plus", "edu_pro":"Edu Pro", "self_serve_business_prolite":"Business Pro Lite"]
        guard let plan = plans[account.text("planType") ?? ""] else { throw SubscriptionIssue.unverified }
        let limits = Limit.codex(quota)
        let allowed = quota["ordinaryUsageAllowed"] as? Bool
        guard allowed != false, !limits.contains(where: { $0.remaining == 0 }),
              quota.object("rateLimits")["spendControlReached"] as? Bool != true else { throw SubscriptionIssue.exhausted }
        guard allowed == true || !limits.isEmpty else { throw SubscriptionIssue.unverified }
        return "ChatGPT " + plan
    }

    static func claude(_ status: Object) throws -> String {
        guard status["loggedIn"] as? Bool == true else { throw SubscriptionIssue.signedOut }
        guard status.text("authMethod") == "claude.ai", status.text("apiProvider") == "firstParty" else {
            throw SubscriptionIssue.alternateBilling
        }
        let plans = ["pro":"Pro", "max":"Max", "ultra":"Ultra", "team":"Team", "enterprise":"Enterprise"]
        guard let plan = plans[status.text("subscriptionType")?.lowercased() ?? ""] else {
            throw SubscriptionIssue.unverified
        }
        return "Claude " + plan
    }

    static func checkClaudeSettings(_ settings: Object) throws {
        guard settings["apiKeyHelper"] == nil, settings.text("forceLoginMethod") != "console" else {
            throw SubscriptionIssue.alternateBilling
        }
        let env = settings.object("env")
        try checkEnvironment(.claude, env.mapValues { String(describing: $0) })
    }

    static func checkAntigravitySettings(_ settings: Object) throws {
        // The default provider uses the user's plan. Explicit model providers can use an API key or cloud billing.
        guard settings["modelProvider"] == nil, settings["apiKey"] == nil,
              settings["enableAdc"] as? Bool != true else { throw SubscriptionIssue.alternateBilling }
    }

    static func googleLogin(_ line: String) throws {
        guard line.hasPrefix("Signed in as "), line.hasSuffix(" (Google OAuth)."),
              !line.contains("\n") else { throw SubscriptionIssue.unverified }
    }

    static func checkGeminiQuota(_ limits: [Limit]) throws {
        guard !limits.isEmpty, limits.allSatisfy({ $0.assistant == .gemini }) else { throw SubscriptionIssue.unverified }
        guard limits.allSatisfy({ $0.remaining > 0 }) else { throw SubscriptionIssue.exhausted }
    }
}
