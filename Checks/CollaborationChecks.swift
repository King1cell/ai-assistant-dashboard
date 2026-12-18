import Foundation
import CryptoKit

extension DemoChecks {
    static func verifyCollaboration(at root: URL) throws {
        let path = root.path
        let location = root.appendingPathComponent("collaboration")
        let store = try Store(directory: location)
        var workspace = Workspace(folder: path)
        workspace.recordQuota([Limit(assistant: .gemini, minutes: 300, remaining: 0, resets: .distantFuture)], for: .gemini)
        try store.save(workspace)
        let saved = try store.workspace()
        let eligible = [Assistant.codex, .gemini].filter { !saved.exhausted($0) }
        try require(Assistant.recommended(for: "조사", among: eligible) == .codex && saved.submissions == 0,
                    "R10 offline recommendation excludes an exhausted provider")

        let id = UUID()
        let plan = WorkPlan(goal: "A local title", steps: [
            .init(agent: .claude, task: "Review mobile tests"),
            .init(agent: .gemini, task: "Research desktop tests"),
            .init(agent: .codex, task: "Check the totals", after: [1, 2])
        ])
        let jobs = try store.proposePlan(plan, id: id, project: path)
        let repeated = try store.proposePlan(plan, id: id, project: path)
        try require(jobs.map(\.id) == repeated.map(\.id) && Conversation.list(in: path, from: repeated).count == 1 &&
                    repeated.allSatisfy { $0.stage == .requested } && store.workspace().submissions == 0,
                    "R06 one plan on repeated registration, no execution before approval")
        func approve(_ job: Job, message: String) throws -> Job {
            var row = job
            row.stage = .sending
            row.messageDigest = Data(SHA256.hash(data: Data(message.utf8)))
            try store.transaction { try store.confirm(row) }
            return row
        }
        var first = try approve(jobs[0], message: "Review mobile tests")
        first.stage = .finished
        first.result = "18/20"
        try store.save(first)
        do {
            _ = try approve(jobs[2], message: "Check the totals")
            throw Failure.unmet("R10 ran before required evidence")
        } catch DashboardError.changed {}
        let pending = try Store(directory: location).steps(id, in: path)
        try require(pending.map(\.stage) == [.finished, .requested, .requested] && pending[0].result == "18/20" &&
                    pending[1].proposalText(in: pending) == "Research desktop tests",
                    "R07 hold later work, keep a completed result, omit unrelated context")
        workspace.recordQuota([Limit(assistant: .gemini, minutes: 300, remaining: 90, resets: nil)], for: .gemini)
        try store.save(workspace)
        var second = try approve(pending[1], message: "Research desktop tests")
        second.stage = .finished
        second.result = "9/10"
        try store.save(second)
        let ready = try store.steps(id, in: path)
        let message = ready[2].proposalText(in: ready) ?? ""
        try require(message.contains("18") && message.contains("9") && !message.contains(plan.goal) &&
                    !message.contains("Review mobile tests") && !message.contains("Research desktop tests"),
                    "R06 forward only the selected answers and final task")
        _ = try approve(ready[2], message: message)
        do {
            _ = try approve(ready[2], message: message)
            throw Failure.unmet("R10 repeat submission")
        } catch DashboardError.changed {}
        let reported = try store.proposePlan(plan, id: id, project: path)
        try require(reported.filter(\.countsAsSubmission).count == 3 && reported[0].result == first.result,
                    "R10 no extra turn for duplicate approval or retrieval")

        let request = WorkPlan(goal: "Two branches", steps: [
            .init(agent: .codex, task: "Review"), .init(agent: .gemini, task: "Research")
        ])
        let group = UUID()
        let branches = try store.proposePlan(request, id: group, project: path, from: .claude)
        var withdrawn = branches[1]
        withdrawn.stage = .stopped
        try store.transaction { try store.confirm(withdrawn) }
        do {
            _ = try approve(branches[1], message: "Research")
            throw Failure.unmet("R07 ran a declined step")
        } catch DashboardError.changed {}
        let remaining = try store.steps(group, in: path)
        try require(remaining.map(\.stage) == [.requested, .stopped] && !remaining.contains(where: \.countsAsSubmission),
                    "R07 refusing one branch leaves the other available without execution")
    }
}
