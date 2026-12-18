import Foundation

extension DemoChecks {
    static func verifyProjects(at root: URL) throws {
        let old: [String: Any] = ["folder": "A", "observing": true, "since": 10,
                                  "lookups": 4, "submissions": 1]
        var workspace = try JSONDecoder().decode(Workspace.self, from: JSONSerialization.data(withJSONObject: old))
        try require(workspace.folder == "A" && workspace.observing && workspace.submissions == 1 &&
                    workspace.lookups == 4 && workspace.since == Date(timeIntervalSinceReferenceDate: 10),
                    "R14 single-folder history and observation preserved")

        let a = Job(project: "A", assistant: .codex, stage: .finished, result: "First")
        let b = Job(project: "B", assistant: .codex, stage: .finished, result: "Second")
        workspace.add("B", observing: true)
        workspace.setObservation(false, in: "B")
        workspace.add("B", observing: true)
        try require(workspace.projects.count == 2 && workspace.observing, "R14 unique projects and independent consent")
        workspace.select(nil)
        try require(workspace.visible([a, b]) == [a, b], "R14 all connected projects")
        workspace.select("B")
        let db = try Store(directory: root.appendingPathComponent("multiple"))
        try db.save(workspace)
        try db.insert(a)
        try db.insert(b)
        var reopened = try Store(directory: root.appendingPathComponent("multiple")).workspace()
        try require(try reopened.visible(db.jobs()) == [b] && reopened.folder == "B" && !reopened.observing,
                    "R14 selected scope restored after restart")
        reopened.disconnect("B")
        try require(try reopened.visible(db.jobs()) == [a] && db.jobs().count == 2,
                    "R14 disconnect hides a project and preserves its result")
        reopened.add("B", observing: true)
        reopened.select("B")
        try require(try reopened.visible(db.jobs()) == [b], "R14 reconnect restores the saved result")
    }
}
