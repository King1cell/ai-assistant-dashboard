import Foundation

// Explicit recipients share only the exact brief. Never include another recipient's answer.
extension Relay {
    private static let personal: [String: Assistant] = ["dots": .dots, "muse": .muse]

    func targets(for caller: Assistant) async throws -> Object {
        try check("targets")
        let identities = try store.identities()
        let folderURL = URL(fileURLWithPath: folder)
        var rows = [Object]()
        for (name, agent) in Self.codeNames.sorted(by: { $0.key < $1.key }) where caller != agent && agent.available {
            guard let options = try? await ModelOption.load(agent, folder: folderURL) else { continue }
            for item in options {
                rows.append(["target": name + ":" + item.base, "name": item.name,
                             "efforts": item.efforts, "preferred": item.preferred])
            }
        }
        for (name, agent) in Self.personal where LocalTool.egoBrowser != nil {
            guard let identity = identities[agent.id], WebDestination(agent, identity: identity) != nil else { continue }
            rows.append(["target": name, "name": identity.name.isEmpty ? agent.id : identity.name, "existingChat": true])
        }
        return ["targets": rows, "max": 3, "executions": 0]
    }

    func batch(_ task: String, caller: Assistant, id: UUID, targets: [String], review: Review? = nil) async throws -> Object {
        try check(task)
        guard (1...3).contains(targets.count), Set(targets).count == targets.count,
              targets.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 150 }) else { throw DashboardError.blocked }
        let existing = try store.relayBatch(id, project: folder)
        if !existing.isEmpty {
            guard existing.allSatisfy({ $0.delegation?.from == caller && $0.request == task }),
                  existing.compactMap(\.relayTarget).sorted() == targets.sorted() else { throw DashboardError.changed }
            return batchReport(existing, group: id)
        }
        let identities = try store.identities()
        let workspace = try store.workspace()
        var accounts = [Assistant: RelayPick.Account]()
        var jobs = [Job]()
        for target in targets {
            let parts = target.components(separatedBy: ":")
            guard let agent = Self.codeNames[parts[0]] ?? Self.personal[parts[0]], caller != agent,
                  !workspace.exhausted(agent) else { throw DashboardError.blocked }
            var job = Job(project: folder, assistant: agent, stage: .requested, request: task,
                          delegation: Delegation(from: caller, group: id))
            job.relayTarget = target
            if agent.personal {
                guard parts.count == 1, LocalTool.egoBrowser != nil, let identity = identities[agent.id],
                      let destination = WebDestination(agent, identity: identity) else { throw DashboardError.blocked }
                job.webFingerprint = destination.fingerprint(for: task)
            } else {
                if accounts[agent] == nil {
                    accounts[agent] = try await RelayPick.Account.inspect(agent, folder: URL(fileURLWithPath: folder))
                }
                guard let account = accounts[agent], parts.count <= 2 else { throw DashboardError.blocked }
                job.relayAccount = account.binding
                if parts.count == 2 {
                    let model = parts[1].components(separatedBy: "@")
                    guard model.count <= 2, let option = account.options.first(where: { $0.base == model[0] })
                    else { throw DashboardError.changed }
                    let fallback = option.efforts.contains(option.preferred) ? option.preferred : option.efforts.first ?? ""
                    let choice = option.selection(model.count == 2 ? model[1] : fallback)
                    guard option.supports(choice) else { throw DashboardError.changed }
                    try choice.validate(for: agent)
                    job.choice = choice
                }
                guard (Limit.allowance(account.limits, model: job.choice?.model ?? account.model) ?? 0) > 0 else {
                    throw SubscriptionIssue.exhausted
                }
            }
            guard !jobs.contains(where: { $0.assistant == agent && $0.choice?.base == job.choice?.base })
            else { throw DashboardError.blocked }
            jobs.append(job)
        }
        let recipients = jobs.map { job -> String in
            if job.assistant.personal {
                let name = identities[job.assistant.id]?.name ?? ""
                return "\(job.assistant.id) · \(name) · 기존 대화에 원문 전달"
            }
            return job.assistant.id + (job.choice.map { " · \($0.model) · \($0.effort)" } ?? " · 기본 설정")
        }
        let decision = try review?(task, recipients) ?? .pending
        for index in jobs.indices { decision.apply(to: &jobs[index]) }
        try store.transaction {
            guard try store.workspace().includes(folder) else { throw DashboardError.blocked }
            try store.reserve(id)
            for job in jobs {
                guard let key = UUID(uuidString: job.id) else { throw DashboardError.storage }
                try store.reserve(key)
                try store.insert(job)
            }
        }
        return batchReport(try store.relayBatch(id, project: folder), group: id)
    }

    func batchReport(_ rows: [Job], group: UUID) -> Object {
        ["group": group.uuidString, "jobs": rows.map(summary), "submitted": rows.filter(\.countsAsSubmission).count]
    }
}
