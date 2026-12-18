import Foundation

extension DemoChecks {
    static func verifyChats(at root: URL) throws {
        let directory = root.appendingPathComponent("chat")
        let database = try Store(directory: directory)
        var workspace = Workspace(folder: "Alpha")
        workspace.add("Beta", observing: false)
        workspace.lastChats = ["Alpha": "notes", "Beta": "ideas"]
        try database.save(workspace)

        let date = Date()
        let first = Job(id: "notes", project: "Alpha", assistant: .claude, stage: .finished,
                        updated: date, request: "Notes", result: "Agenda", thread: UUID().uuidString)
        let next = Job(project: "Alpha", assistant: .gemini, stage: .finished, updated: date.addingTimeInterval(1),
                       request: "Research", result: "Sources", thread: UUID().uuidString, conversation: "notes")
        let other = Job(project: "Beta", assistant: .claude, stage: .finished, result: "Private",
                        thread: UUID().uuidString, conversation: "notes")
        let terminal = Job(project: "Alpha", assistant: .claude, stage: .finished, cursor: Cursor(file: 1, modified: date))
        for job in [next, other, first, terminal] { try database.insert(job) }
        let reopened = try Store(directory: directory)
        let chats = Conversation.list(in: "Alpha", from: try reopened.jobs())
        try require(try reopened.workspace().lastChats == workspace.lastChats && chats.count == 1 &&
                    chats.first?.turns == [first, next], "R18 projects, local history and follow-up order on reopen")
        try require(chats.first?.previousSession(for: .claude)?.thread == first.thread &&
                    chats.first?.previousSession(for: .codex) == nil &&
                    chats.first?.previousAnswer(for: .claude) == "Sources" &&
                    chats.first?.previousAnswer(for: .gemini) == nil, "R19 session scope and answer sharing")

        let group = UUID()
        for to in [Assistant.codex, .gemini] {
            _ = try database.propose(id: UUID(), project: "Alpha", from: .claude, to: to, group: group, text: "Review")
        }
        let grouped = Conversation.list(in: "Alpha", from: try reopened.jobs())
        try require(grouped.count == 2 && grouped.contains { $0.turns.compactMap(\.delegation).count == 2 },
                    "R18 related handoffs share a conversation")

        let available: [Assistant] = [.claude, .codex, .gemini]
        try require(Assistant.recommended(for: "출처 조사", among: available) == .gemini &&
                    Assistant.recommended(for: "문서 검토", among: available) == .claude &&
                    Assistant.recommended(for: "코드 구현", among: available) == .codex &&
                    Assistant.recommended(for: "계속", among: available, previous: .gemini) == .gemini &&
                    Assistant.recommended(for: "계속", among: [.claude], previous: .gemini) == .claude,
                    "R20 local assignment, follow-ups and exclusions")

        let count = Usage(input: 2000, output: 150, cached: 80)
        let earlier = Usage(input: 1200, output: 100, cached: 60)
        try require(count.since(earlier) == Usage(input: 800, output: 50, cached: 20) &&
                    count.since(nil) == nil && earlier.since(count) == nil, "R21 per-turn usage or unknown")
    }
}
