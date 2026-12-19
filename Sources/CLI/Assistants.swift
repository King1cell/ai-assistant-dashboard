import Foundation

extension Relay {
    // This command serves the connected dot only. It has no caller or recipient selector.
    func assistants(_ args: [String]) async throws -> Object {
        guard ProcessInfo.processInfo.environment["DASHBOARD_CHILD"] == nil else { throw DashboardError.blocked }
        let identities = try store.identities()
        let dots = identities[Assistant.dots.id].flatMap { WebDestination(.dots, identity: $0) }
        let muse = identities[Assistant.muse.id].flatMap { WebDestination(.muse, identity: $0) }
        func name(_ agent: Assistant) -> String {
            let custom = identities[agent.id]?.name ?? ""
            return custom.isEmpty ? agent.id : custom
        }

        if args.isEmpty {
            let settings = try store.briefing()
            var feeds = Object()
            for feed in [Feed.muse, .instagram] {
                if let entry = settings.feeds[feed.id] {
                    let matched = entry.source == muse && entry.recipient == dots
                    feeds[feed.id] = ["state": matched ? "configured" : "connection_changed",
                                      "checked": ISO8601DateFormatter().string(from: entry.checked)]
                }
            }
            if let mail = settings.mail, mail.enabled {
                feeds[Feed.mail.id] = mail.recipient == dots ? mail.issue?.rawValue ?? "configured" : "connection_changed"
            }
            var info: Object = ["lead": name(.dots), "leadConfigured": dots?.profile != nil,
                                "muse": name(.muse), "museConfigured": muse != nil,
                                "duet": name(.duet), "feeds": feeds]
            if let pending = try store.dotRequest(), !pending.expired { info["pending"] = pending.id.uuidString }
            return info
        }

        guard let dots, dots.profile != nil, let muse, try store.workspace().includes(folder) else {
            throw DashboardError.connection
        }
        if args == ["prepare"] {
            guard let input = try FileHandle.standardInput.readToEnd(), input.count <= 32768,
                  let text = String(data: input, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            else { throw DashboardError.blocked }
            try check(text)
            let pending = DotRequest(id: UUID(), created: Date(), lead: dots, target: muse, name: name(.muse), text: text)
            try store.saveDotRequest(pending)
            return ["id": pending.id.uuidString, "question": pending.question, "submitted": false]
        }

        guard args.count == 2, ["send", "result"].contains(args[0]), let id = UUID(uuidString: args[1]) else {
            throw DashboardError.blocked
        }
        if let job = try store.job(id.uuidString) {
            guard job.project == folder, job.delegation?.from == .dots, job.assistant == .muse,
                  job.relayTarget == "muse" else { throw DashboardError.blocked }
            return try await query(args[0] == "result" ? "result" : "progress", id: id, caller: .dots,
                                   seconds: args[0] == "result" ? 40 : 0)
        }

        guard args[0] == "send", let pending = try store.dotRequest(), pending.id == id,
              !pending.expired, pending.lead == dots, pending.target == muse, pending.name == name(.muse)
        else { throw DashboardError.changed }
        let receipt = await EgoSession.converse(dots, source: "dot-confirmation",
            after: dots.fingerprint(for: pending.question), folder: URL(fileURLWithPath: folder))
        guard receipt.status == .read, let confirmation = receipt.confirmation else {
            return ["state": "confirmation_missing", "submitted": false, "next": "do_not_resend"]
        }
        return summary(try store.queue(pending, confirmation: confirmation, project: folder))
    }
}
