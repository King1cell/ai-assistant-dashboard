import Foundation

extension Job {
    // Older requests have no conversation key. Only an explicit handoff group links them.
    var chatID: String {
        if let conversation { return conversation }
        if let delegation { return "\(delegation.from.id)/\(delegation.group.uuidString)" }
        return id
    }

    var started: Date { created ?? updated }
}

struct Conversation: Identifiable {
    let id: String
    let project: String
    let turns: [Job]
    var first: Job { turns[0] }
    var last: Job { turns[turns.count - 1] }
    var progress: Job { turns.first { $0.stage.active } ?? turns.first { $0.stage.needsAttention } ?? last }

    static func list(in project: String, from records: [Job]) -> [Self] {
        let local = records.filter { $0.project == project && !$0.external && $0.auxiliary == nil }
        return Dictionary(grouping: local, by: \.chatID).map { key, jobs in
            Self(id: key, project: project, turns: jobs.sorted {
                if let a = $0.step, let b = $1.step, a.group == b.group { return a.number < b.number }
                return $0.started == $1.started ? $0.id < $1.id : $0.started < $1.started
            })
        }.sorted { $0.last.started > $1.last.started }
    }

    func previousSession(for assistant: Assistant) -> Job? {
        guard !assistant.personal, let job = turns.last(where: { $0.assistant == assistant && $0.coordination?.role != .helper }),
              job.canContinue, let thread = job.thread, UUID(uuidString: thread) != nil,
              assistant != .codex || job.turn != nil else { return nil }
        return job
    }

    func previousAnswer(for assistant: Assistant) -> String? {
        guard last.stage == .finished, last.coordination?.role != .helper, last.assistant != assistant else { return nil }
        return last.result
    }

    func auxiliary(in records: [Job]) -> [Job] {
        records.filter { row in
            guard row.project == project, let hook = row.auxiliary else { return false }
            return turns.contains { $0.assistant == hook.source && $0.thread?.lowercased() == hook.parent }
        }
    }
}

extension Usage {
    // Codex reports session totals. A missing or reset baseline is not a zero-token turn.
    func since(_ previous: Usage?) -> Usage? {
        guard let previous, input >= previous.input, output >= previous.output else { return nil }
        func delta(_ now: Int?, _ before: Int?) -> Int? {
            guard let now, let before, now >= before else { return nil }
            return now - before
        }
        return Usage(input: input - previous.input, output: output - previous.output,
                     cached: delta(cached, previous.cached), cacheWrite: delta(cacheWrite, previous.cacheWrite),
                     thinking: delta(thinking, previous.thinking))
    }
}
