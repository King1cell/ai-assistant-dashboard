import Foundation

@main enum Relay {
    static let codeNames: [String: Assistant] = ["codex": .codex, "claude": .claude, "gemini": .gemini]
    static func main() {
        do { try run() }
        catch {
            print(#"{"error":"Check the connected folder, request ID, route and app status. Do not resend."}"#)
            exit(1)
        }
    }

    static func emit(_ value: Object) throws {
        let bytes = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
        try FileHandle.standardOutput.write(contentsOf: bytes + Data([10]))
    }

    static func run() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let verb = args.first else {
            print("dashboard doctor | suggest | submit FROM TO UUID [GROUP_UUID] | status UUID | wait UUID | cancel UUID")
            return
        }
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path
        let location = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
            .deletingLastPathComponent().appendingPathComponent("DashboardData")
        guard FileManager.default.fileExists(atPath: location.appendingPathComponent("dashboard.sqlite").path) else {
            throw DashboardError.storage
        }
        let store = try Store(directory: location)
        let connected = try store.workspace().includes(folder)
        if verb == "doctor" {
            try emit(["version": 1, "connected": connected, "available": codeNames.filter { $0.value.available }.keys.sorted(),
                      "approval": "desktop", "retries": 0, "gemini": "Antigravity"])
            return
        }
        guard connected else { throw DashboardError.blocked }
        if verb == "suggest" || verb == "submit" {
            guard ProcessInfo.processInfo.environment["DASHBOARD_CHILD"] == nil,
                  let text = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8),
                  !text.isEmpty, text.utf8.count <= 32768 else { throw DashboardError.blocked }
            if verb == "suggest" {
                let match = Assistant.recommended(for: text, among: codeNames.values.filter(\.available))
                try emit(["candidate": match?.id ?? "", "executions": 0])
                return
            }
            guard [4,5].contains(args.count), let from = codeNames[args[1]], let to = codeNames[args[2]],
                  let id = UUID(uuidString: args[3]), let parent = UUID(uuidString: args.last!)
            else { throw DashboardError.blocked }
            let job = try store.propose(id: id, project: folder, from: from, to: to, group: parent, text: text)
            try emit(["id": job.id, "state": job.stage.rawValue, "target": to.id])
            return
        }
        guard ["wait","status","cancel"].contains(verb), args.count == 2,
              let id = UUID(uuidString: args[1])?.uuidString else { throw DashboardError.blocked }
        let deadline = Date().addingTimeInterval(verb == "wait" ? 90 : 0)
        while true {
            guard var job = try store.job(id), job.delegation != nil, job.project == folder,
                  try store.workspace().includes(folder) else { throw DashboardError.blocked }
            if verb == "cancel", job.stage == .requested {
                job.stage = .stopped
                job.updated = Date()
                try store.transaction { try store.confirm(job) }
            }
            if Date() >= deadline || !(job.stage.active || job.stage == .requested) {
                var reply: Object = ["id": id, "state": job.stage.rawValue, "target": job.assistant.id]
                if job.stage == .finished { reply["result"] = job.result }
                try emit(reply)
                return
            }
            Thread.sleep(forTimeInterval: 0.65)
        }
    }
}
