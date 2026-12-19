import Foundation

// Offline checks use only synthetic files under the build's work directory.
@main enum DemoChecks {
    enum Failure: Error { case unmet(String) }

    static func require(_ valid: Bool, _ condition: String) throws {
        guard valid else { throw Failure.unmet(condition) }
        print("PASS · \(condition)")
    }

    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("checks-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appendingPathComponent("회의 자료")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let history = ClaudeHistory(root: root.appendingPathComponent("sessions"))
        let file = history.root.appendingPathComponent(ClaudeHistory.slug(project.path))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let session = UUID().uuidString
        let source = file.appendingPathComponent(session + ".jsonl")
        let path = project.path
        var workspace = Workspace(folder: path, observing: true)
        try require(try history.changes(in: workspace, previous: []).isEmpty, "R01 empty folder")
        func entry(_ type: String, project: String, offset: TimeInterval = 0) throws -> Data {
            let time = ISO8601DateFormatter().string(from: Date().addingTimeInterval(offset))
            let message: Object = ["content": "PRIVATE BODY", "model": "example", "stop_reason": "end_turn"]
            return try JSONSerialization.data(withJSONObject: [
                "cwd": project, "sessionId": session, "type": type, "message": message, "timestamp": time
            ]) + Data([10])
        }
        let user = try entry("user", project: path)
        let done = try entry("assistant", project: path)
        let old = try entry("user", project: path, offset: -31 * 86400)
        let foreign = try entry("assistant", project: path + "-other")
        try (old + foreign).write(to: source)
        try require(try history.changes(in: workspace, previous: []).isEmpty, "R01 scope and retention")
        try (user + done.dropLast()).write(to: source)
        var first = try history.changes(in: workspace, previous: [])
        try require(first.count == 1 && first[0].displayedStage == .running, "M1 partial line")
        let writer = try FileHandle(forWritingTo: source)
        try writer.seekToEnd()
        try writer.write(contentsOf: Data([10]))
        try writer.close()
        let final = try history.changes(in: workspace, previous: first)
        try require(final.count == 1 && final[0].stage == .finished && final[0].id == first[0].id, "M1 cursor and session identity")
        try require(try history.changes(in: workspace, previous: final).isEmpty, "R01 no duplicate external job")
        try done.write(to: source, options: .atomic)
        first = try history.changes(in: workspace, previous: final)
        try require(first.first?.id == final[0].id, "M1 replacement and truncation")
        try require(!String(decoding: try JSONEncoder().encode(final), as: UTF8.self).contains("PRIVATE BODY"),
                    "R01 metadata only")
        workspace.observing = false
        try require(try history.changes(in: workspace, previous: []).isEmpty, "R01 observation revoked")

        let url = project.appendingPathComponent("meeting.md")
        let text = "Team meeting\n- Prepare notes."
        try text.write(to: url, atomically: true, encoding: .utf8)
        let draft = try Draft(request: "List tasks", attachment: Attachment(url, in: path))
        try require(draft.payload == "List tasks\n\n" + text, "R05 no tracking text")
        let directory = root.appendingPathComponent("records")
        var app = Job(project: path, assistant: .codex, stage: .sending, request: draft.request)
        app.thread = UUID().uuidString
        do {
            let db = try Store(directory: directory)
            try db.save(final[0])
            try db.insert(app)
            do {
                try db.insert(app)
                throw Failure.unmet("accepted duplicate request")
            } catch DashboardError.storage {}
        }
        do {
            let reopened = try Store(directory: directory)
            let jobs = try reopened.jobs()
            try require(jobs.count == 2 && jobs.filter(\.resumable).count == 1, "R03 one pending receipt")
            app.stage = .finished
            app.result = "Prepare notes."
            try reopened.save(app)
        }
        let restored = try Store(directory: directory).jobs()
        try require(restored.count == 2 && restored.contains(app) && restored.contains(final[0]),
                    "R03 one of each after relaunch")
        try require(Limit.codex([:]).isEmpty, "R04 missing limit stays unknown")
        try await verifyDelivery(project: project, directory: root.appendingPathComponent("delivery"))
        try verifyProjects(at: root)
        try verifyHandoff(at: root)
        try verifyCollaboration(at: root)
        try verifyCoordination()
        try verifySubscriptionOnly()
        try verifyUsage()
        try verifyChats(at: root)
        try verifyPersonalChat(at: root)
        try verifyDailyReview(at: root)
    }
}
