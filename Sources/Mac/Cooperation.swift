import Foundation

@MainActor enum ReviewedAgent {
    case codex(Codex, Profile)
    case command(CommandReview)

    func close() {
        if case .codex(let client, _) = self { client.close() }
    }
}

extension ReviewedAgent {
    @MainActor static func prepareRelay(_ job: Job, binding: Data, folder: URL) async throws -> ReviewedAgent {
        let agent = job.assistant
        if let choice = job.choice {
            try choice.validate(for: agent)
            guard try await ModelOption.load(agent, folder: folder).contains(where: { $0.supports(choice) })
            else { throw DashboardError.changed }
        }
        if agent == .codex {
            let client = try Codex(folder: folder)
            do {
                let snapshot = try await client.prepare(choice: job.choice)
                guard snapshot.accountSettings == binding, let profile = snapshot.profile,
                      !snapshot.exhausted, (Limit.allowance(snapshot.limits, model: profile.model) ?? 0) > 0 else { throw DashboardError.changed }
                return .codex(client, profile)
            } catch { client.close(); throw error }
        }
        let current = try await Task.detached {
            try CommandReview.checkAccount(agent, at: folder, choice: job.choice)
        }.value
        guard current.review.settings == binding,
              (Limit.allowance(current.limits, model: current.review.model) ?? 0) > 0 else {
            throw DashboardError.changed
        }
        return .command(current.review)
    }
}
