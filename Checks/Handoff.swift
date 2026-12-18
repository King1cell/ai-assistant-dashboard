import Foundation

extension DemoChecks {
    static func verifyHandoff(at root: URL) throws {
        let db = try Store(directory: root.appendingPathComponent("relay"))
        let folder = root.path
        try db.save(Workspace(folder: folder))
        let first = UUID(), group = UUID()
        let task = try db.propose(id: first, project: folder, from: .claude, to: .codex, group: group, text: "Review")
        let second = try db.propose(id: UUID(), project: folder, from: .claude, to: .gemini, group: group, text: "Research")
        let repeatTask = try db.propose(id: first, project: folder, from: .claude, to: .codex, group: group, text: "Review")
        try require(try db.jobs().count == 2 && repeatTask == task && task.delegation == second.delegation &&
                    task.stage == .requested && db.workspace().submissions == 0, "R06 two related requests wait without submitting")
        var cancelled = task
        cancelled.stage = .stopped
        try db.transaction { try db.confirm(cancelled) }
        var late = task
        late.stage = .sending
        do {
            try db.transaction { try db.confirm(late) }
            throw Failure.unmet("R07 withdrawn request sent")
        } catch DashboardError.changed {}
        try require(try db.job(task.id)?.stage == .stopped && db.workspace().submissions == 0,
                    "R07 cancellation prevents late approval")
        var claimed = second
        claimed.stage = .sending
        try db.transaction { try db.confirm(claimed) }
        claimed.stage = .finished
        claimed.result = "Receipt"
        try db.save(claimed)
        let again = try db.propose(id: UUID(uuidString: second.id)!, project: folder, from: .claude,
                                   to: .gemini, group: group, text: "Research")
        try require(again.result == "Receipt" && again.id == second.id, "R06 original result on duplicate retrieval")
        try require(Assistant.recommended(for: "조사", among: [.claude]) == .claude &&
                    Assistant.recommended(for: "조사", among: []) == nil, "R08 unavailable Gemini excluded")
        try require(Assistant.recommended(for: "조사", among: [.claude, .gemini]) == .gemini,
                    "R10 single suggestion")

        let coding = BenchmarkBoard(scores: ["gpt-6-2-astra@xhigh": 89, "claude-fable-5-2@high": 86, "gemini-4-neon@high": 83])
        let prose = BenchmarkBoard(scores: ["gpt-6-2-astra@xhigh": 83, "claude-fable-5-2@high": 94, "gemini-4-neon@high": 84])
        let boards = BenchmarkSet(boards: [.artificialAnalysis: coding, .text: prose])
        func account(_ agent: Assistant, _ name: String, _ level: String) -> RelayPick.Account {
            .init(model: name, limits: [Limit(assistant: agent, minutes: 300, remaining: 50)],
                  options: [ModelOption(agent: agent, base: name, name: name, efforts: [level], preferred: level)])
        }
        let accounts: [Assistant: RelayPick.Account] = [
            .codex: account(.codex, "gpt-6.2-astra", "xhigh"),
            .claude: account(.claude, "claude-fable-5-2", "high"),
            .gemini: account(.gemini, "gemini-4-neon", "high")
        ]
        let code = try RelayPick.select("코딩", from: .codex, accounts: accounts, benchmarks: boards)
        let writing = try RelayPick.select("글쓰기", from: .claude, accounts: accounts, benchmarks: boards)
        let swift = try RelayPick.select("코딩", from: .gemini, accounts: accounts, benchmarks: boards)
        try require(code.target == .claude && writing.target == .gemini && swift.target == .codex &&
                    swift.choice?.model == "gpt-6.2-astra" && swift.choice?.effort == "xhigh",
                    "R06 all three callers route by task score without delegating back to themselves")
        let automatic = UUID()
        let proposal = try db.propose(id: automatic, project: folder, from: .gemini, to: .codex,
                                      group: automatic, text: "코딩", pick: swift)
        let stored = try Store(directory: root.appendingPathComponent("relay")).job(automatic.uuidString)
        try require(stored == proposal && stored?.stage == .requested && stored?.relayRoute?.score == 89,
                    "R06 Antigravity proposal preserves the route and waits for permission")

        let id = UUID()
        let accepted = try db.propose(id: id, project: folder, from: .gemini, to: .codex, group: id,
                                      text: "코딩", pick: swift, decision: .approved)
        var changed = accepted
        changed.request = "다른 작업"
        var redirected = accepted
        redirected.assistant = .claude
        try require((try? db.takeRelay(changed)) == nil && (try? db.takeRelay(redirected)) == nil,
                    "R06 a main-session confirmation is limited to the approved request and recipient")
        let confirmedRelay = try db.takeRelay(accepted)
        try require(confirmedRelay.request == accepted.request && confirmedRelay.choice == accepted.choice &&
                    (try? db.takeRelay(accepted)) == nil && (try? db.takeRelay(proposal)) == nil,
                    "R06 a confirmed worker can start once, and a pending worker cannot start")
        let denied = UUID()
        let refused = try db.propose(id: denied, project: folder, from: .gemini, to: .codex, group: denied,
                                     text: "코딩", pick: swift, decision: .declined)
        try require(refused.stage == .stopped && !refused.countsAsSubmission && (try? db.takeRelay(refused)) == nil,
                    "R06 refusing the main-session confirmation prevents execution")

        let otherFolder = root.appendingPathComponent("Second").path
        let firstHandoff = UUID()
        let incoming = try db.propose(id: firstHandoff, project: otherFolder, from: .gemini, to: .codex,
                                      group: firstHandoff, text: "코딩", pick: swift, decision: .approved, connect: true)
        let before = try db.workspace()
        let after = try db.receiveProjects(in: before)
        let received = try db.job(incoming.id)
        try require(!before.includes(otherFolder) && after.folder == before.folder && after.includes(folder) &&
                    after.projects.first { $0.path == otherFolder }?.observing == false &&
                    received?.project == otherFolder && received?.request == incoming.request &&
                    received?.relayApproval == .queued, "R06 first global handoff keeps the selection, approval and chat privacy")
        var disconnected = after
        disconnected.disconnect(otherFolder)
        try db.save(disconnected)
        let refreshed = try db.receiveProjects(in: disconnected)
        try require(!refreshed.includes(otherFolder), "R06 refreshing does not reconnect a disconnected project")

        let parent = UUID().uuidString
        let header = "너는 작업 일지 기록 담당이다. 옵시디언에 기록해라.\n대화록 파일 /.codex/sessions/\(parent).jsonl"
        guard var log = Auxiliary(firstMessage: header) else { throw Failure.unmet("R15 log missing") }
        try require(log.usage == nil && log.source == .codex, "R15 missing log usage is unknown")
        let amount = Usage(input: 3, output: 10, cached: 100, cacheWrite: 20)
        log.record(amount, id: "part-one")
        log.record(amount, id: "part-one")
        log.record(Usage(input: 4, output: 15, cached: 70, cacheWrite: 90), id: "part-two")
        try require(log.count == 2 && log.usage == Usage(input: 7, output: 25, cached: 170, cacheWrite: 110),
                    "R15 separate cache counters and unique responses")
        try require(!String(decoding: try JSONEncoder().encode(log), as: UTF8.self).contains("sessions/"),
                    "R15 no transcript path retained")
        let dot = Identity(name: "Example", avatar: Data([1, 2]), instructions: "Brief", address: "https://chatgpt.com/dots")
        let muse = Identity(name: "Sample", instructions: "Detailed", address: "https://muse.ai/")
        try db.saveIdentities([Assistant.dots.id: dot, Assistant.muse.id: muse])
        let profiles = try Store(directory: root.appendingPathComponent("relay")).identities()
        try require(profiles[Assistant.dots.id] == dot && profiles[Assistant.muse.id] == muse,
                    "R16 distinct assistant profiles after reopen")
        try require(dot.destination(for: .dots) != nil && muse.destination(for: .muse) != nil &&
                    dot.destination(for: .muse) == nil && muse.destination(for: .dots) == nil &&
                    Identity(address: "https://chatgpt.com.example.org/dots").destination(for: .dots) == nil,
                    "R16 service-specific links")
    }
}
