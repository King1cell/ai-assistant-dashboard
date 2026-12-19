import Foundation

// Persist the decision with the proposal, so another lookup never changes an approved route.
struct RelayRoute: Codable, Equatable {
    let kind: String
    let source: String?
    let score: Double?
    let remaining: Int
    let checked: Date
}

struct RelayPick {
    let target: Assistant
    let choice: ModelChoice?
    let route: RelayRoute
    let binding: Data?

    struct Account {
        let model: String?
        let limits: [Limit]
        let options: [ModelOption]
        var binding: Data?

        @MainActor static func inspect(_ agent: Assistant, folder: URL) async throws -> Self {
            let model: String?
            let limits: [Limit]
            let binding: Data?
            if agent == .codex {
                let client = try Codex(folder: folder)
                defer { client.close() }
                let snapshot = try await client.inspect()
                _ = try snapshot.subscription.get()
                binding = snapshot.accountSettings
                model = snapshot.model
                limits = snapshot.limits
            } else {
                let account = try await Task.detached { try CommandReview.checkAccount(agent, at: folder) }.value
                binding = account.review.settings
                model = account.review.model
                limits = account.limits
            }
            let options = (try? await ModelOption.load(agent, folder: folder)) ?? []
            return Account(model: model, limits: limits, options: options, binding: binding)
        }
    }

    static func select(_ task: String, from caller: Assistant, accounts: [Assistant: Account],
                       benchmarks: BenchmarkSet) throws -> Self {
        let kind = WorkKind.deliverable(task)
        let others = accounts.filter { $0.key != caller && !$0.key.personal }
        let choices = others.values.flatMap { account in
            account.options.flatMap { $0.available(with: account.limits) }
        }
        let best = benchmarks.ranked(kind, choices: choices).first
        let defaults = others.filter { (Limit.allowance($0.value.limits, model: $0.value.model) ?? 0) > 0 }
        guard let target = best?.choice.agent ?? kind.recommend(among: Array(defaults.keys)),
              let account = others[target],
              let remaining = Limit.allowance(account.limits, model: best?.choice.model ?? account.model),
              remaining > 0 else { throw SubscriptionIssue.unverified }
        return Self(target: target, choice: best?.choice,
                    route: RelayRoute(kind: kind.rawValue, source: best?.source.title, score: best?.score,
                                      remaining: remaining, checked: Date()), binding: account.binding)
    }

    @MainActor static func inspect(_ task: String, from caller: Assistant, folder: URL,
                                  workspace: Workspace, cache: URL) async throws -> Self {
        var accounts = [Assistant: Account]()
        await withTaskGroup(of: (Assistant, Account?).self) { group in
            for agent in PlanAccess.agents where agent != caller && agent.available && !workspace.exhausted(agent) {
                group.addTask { (agent, try? await Account.inspect(agent, folder: folder)) }
            }
            for await (agent, account) in group { accounts[agent] = account }
        }
        // Reuse the catalog obtained for the handoff. Moa never starts idle model sessions.
        let options = accounts.values.flatMap(\.options).flatMap(\.configurations)
        let keys = Set(options.compactMap(BenchLeaderProfile.key))
        if !keys.isEmpty, let bytes = try? JSONEncoder().encode(keys.sorted()) {
            try? bytes.write(to: cache.appendingPathComponent("benchmark-models.json"), options: .atomic)
        }
        let data = try? Data(contentsOf: cache.appendingPathComponent("benchmarks.json"))
        let benchmarks = data.flatMap { try? JSONDecoder().decode(BenchmarkSet.self, from: $0) } ?? BenchmarkSet()
        return try select(task, from: caller, accounts: accounts, benchmarks: benchmarks)
    }
}
