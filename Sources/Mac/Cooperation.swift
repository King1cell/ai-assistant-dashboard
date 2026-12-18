import Foundation

// A preview pins the login, execution settings and web destination for this one request.
struct Participant {
    enum Route {
        case command(CommandReview)
        case codex(Data)
        case personal(WebDestination)
    }
    let route: Route
    var limits: [Limit]
    let settings: ModelSettings?

    var remaining: Int? { Limit.allowance(limits, model: settings?.model) }
    var ready: Bool {
        if case .personal = route { return true }
        return (remaining ?? 0) > 0
    }

    init(_ review: CommandReview, limits: [Limit]) {
        route = .command(review)
        self.limits = limits
        settings = ModelSettings(review)
    }

    init?(_ snapshot: Inspection) {
        guard !snapshot.exhausted, (try? snapshot.subscription.get()) != nil,
              let settings = snapshot.accountSettings else { return nil }
        route = .codex(settings)
        limits = snapshot.limits
        self.settings = snapshot.profile.map(ModelSettings.init) ?? snapshot.configuration
    }

    init(_ destination: WebDestination) {
        route = .personal(destination)
        limits = []
        settings = nil
    }

    @MainActor static func check(_ assistant: Assistant, folder: URL, verifyAccess: Bool = false, choice: ModelChoice? = nil) async -> Self? {
        do {
            if assistant == .codex {
                let client = try Codex(folder: folder)
                defer { client.close() }
                // Only an explicit permission check or the handoff review resolves session defaults.
                if verifyAccess { return try await Self(client.prepare(ephemeral: true)) }
                return try await Self(client.inspect())
            }
            let account = try await Task.detached { try CommandReview.checkAccount(assistant, at: folder, choice: choice) }.value
            return Self(account.review, limits: account.limits)
        } catch { return nil }
    }

    // Recheck every automatic submission. A changed account or route never gets a fallback.
    @MainActor func prepare(folder: URL, prior: Job? = nil, choice: ModelChoice? = nil) async throws -> ReviewedAgent {
        if let choice {
            guard choice.agent == settings?.agent,
                  try await ModelOption.load(choice.agent, folder: folder).contains(where: { $0.supports(choice) })
            else { throw DashboardError.changed }
        }
        switch route {
        case .codex(let settings):
            let client = try Codex(folder: folder)
            do {
                var expected = self.settings
                if let choice {
                    expected?.model = choice.model
                    expected?.effort = choice.effort
                }
                let snapshot = try await client.prepare(resuming: prior, choice: choice ?? prior?.choice)
                guard snapshot.accountSettings == settings, let profile = snapshot.profile,
                      Participant(snapshot)?.ready == true, ModelSettings(profile) == expected else { throw DashboardError.changed }
                return .codex(client, profile)
            } catch { client.close(); throw error }
        case .command(var approved):
            if let choice {
                approved.model = choice.model
                approved.effort = choice.effort
                approved.choice = choice
            }
            guard let now = await Self.check(approved.assistant, folder: folder, choice: approved.choice), now.ready,
                  case .command(let current) = now.route, approved == current else { throw DashboardError.changed }
            return .command(approved)
        case .personal: throw DashboardError.blocked
        }
    }
}

extension Assistant {
    var specialty: String {
        switch self {
        case .gemini: "research, sources, visual analysis via Antigravity"
        case .codex: "implementation, debugging, tests"
        case .claude: "design, review, writing, reasoning"
        case .dots: "personal assistant, coordination"
        case .muse: "Instagram, Threads, trends"
        case .duet: ""
        }
    }
}

extension Dashboard {
    var cooperating: Bool { draft.collaborate && reviewing == nil && !draft.assistant.personal }
    // A model-specific cap on the desktop default must not hide other eligible models.
    func helperAllowance(_ agent: Assistant) -> Int? {
        guard let participant = participants[agent], !agent.personal, exclusion(agent) == nil else { return nil }
        guard draft.automatic, let options = modelOptions[agent], !options.isEmpty else { return participant.remaining }
        return options.compactMap { option in
            Limit.allowance(participant.limits, model: option.base)
        }.max()
    }

    func helperReady(_ agent: Assistant) -> Bool {
        if agent.personal { return participants[agent]?.ready == true }
        return (helperAllowance(agent) ?? 0) > 0
    }

    var helpers: [Assistant] {
        Assistant.allCases.filter { $0 != draft.assistant && allowedHelpers.contains($0) && helperReady($0) }
    }

    func prepareHelpers(lead: Participant?, folder: URL) async {
        guard cooperating, let lead, lead.ready else { return }
        let main = draft.assistant
        var options = [main: lead]
        let others = PlanAccess.agents.filter { $0 != main && $0.available }
        await withTaskGroup(of: (Assistant, Participant?).self) { group in
            for agent in others {
                group.addTask { (agent, await Participant.check(agent, folder: folder, verifyAccess: true)) }
            }
            for await (agent, participant) in group { options[agent] = participant }
        }
        guard composing, cooperating, draft.assistant == main, draftPath == folder.path, !Task.isCancelled else { return }
        if LocalTool.egoBrowser != nil {
            for agent in [Assistant.dots, .muse] {
                if let destination = WebDestination(agent, identity: identity(agent)) {
                    options[agent] = Participant(destination)
                }
            }
        }
        participants = options
        allowedHelpers = Set(others.filter { helperReady($0) })
    }
}

extension BenchmarkSet.Match {
    func reason(_ kind: WorkKind) -> String {
        let name = source == .benchLeader ? source.title + " · " + kind.label : source.title
        return name + " · " + score.formatted(.number.precision(.fractionLength(0...2)))
    }
}

extension WorkKind {
    var label: String {
        switch self {
        case .research: tr("조사·검색", "Research")
        case .design: tr("UI 디자인", "UI design")
        case .writing: tr("작성·검토", "Writing")
        case .coding: tr("코딩", "Coding")
        case .reasoning: tr("추론", "Reasoning")
        case .agentic: tr("도구 사용", "Tool use")
        case .longContext: tr("장문 처리", "Long context")
        case .knowledge: tr("지식", "Knowledge")
        case .vision: tr("이미지 분석", "Image analysis")
        case .followUp: tr("후속 요청", "Follow-up")
        }
    }
}

extension Participant {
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
                      Participant(snapshot)?.ready == true else { throw DashboardError.changed }
                return .codex(client, profile)
            } catch { client.close(); throw error }
        }
        guard let current = await check(agent, folder: folder, choice: job.choice), current.ready,
              case .command(let review) = current.route, review.settings == binding else { throw DashboardError.changed }
        return .command(review)
    }
}
