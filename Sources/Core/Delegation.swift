import Foundation

struct Delegation: Codable, Equatable {
    let from: Assistant
    let group: UUID
}

extension Assistant {
    var available: Bool {
        switch self {
        case .claude: LocalTool.claude != nil
        case .gemini: LocalTool.antigravity != nil
        case .codex: LocalTool.codex != nil
        default: false
        }
    }

    static func recommended(for text: String, among candidates: [Assistant]) -> Assistant? {
        let request = text.lowercased()
        let choices: [Assistant]
        if ["조사", "검색", "출처", "research", "search"].contains(where: request.contains) {
            choices = [.gemini, .claude, .codex]
        } else if ["문장", "문서", "요약", "검토", "review", "summar"].contains(where: request.contains) {
            choices = [.claude, .codex, .gemini]
        } else { choices = [.codex, .claude, .gemini] }
        return choices.first(where: candidates.contains)
    }
}

// A skill can propose a task. Only the Mac app can claim and run it.
extension Store {
    func propose(id: UUID, project: String, from: Assistant, to: Assistant,
                 group: UUID, text: String) throws -> Job {
        let proposal = Job(id: id.uuidString, project: project, assistant: to, stage: .requested,
                           request: text, delegation: Delegation(from: from, group: group))
        guard from != to, [.codex, .claude].contains(from), !to.manual,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 32768,
              !text.contains("\0") else { throw DashboardError.blocked }
        var result = proposal
        try transaction {
            guard try workspace().includes(project) else { throw DashboardError.blocked }
            if let saved = try job(id.uuidString) {
                guard saved.delegation == proposal.delegation, saved.project == project,
                      saved.assistant == to, saved.request == text else { throw DashboardError.changed }
                result = saved
            } else {
                try reserve(id)
                try insert(proposal)
            }
        }
        return result
    }

    func confirm(_ next: Job) throws {
        guard [.sending, .stopped].contains(next.stage), let saved = try job(next.id),
              saved.stage == .requested, saved.delegation != nil,
              saved.delegation == next.delegation, saved.project == next.project,
              saved.assistant == next.assistant, saved.request == next.request,
              try workspace().includes(saved.project) else { throw DashboardError.changed }
        try save(next)
    }
}
