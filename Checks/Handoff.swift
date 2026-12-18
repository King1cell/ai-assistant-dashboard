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
