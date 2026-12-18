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

    static func recommended(for text: String, among candidates: [Assistant], previous: Assistant? = nil) -> Assistant? {
        WorkKind(text).recommend(among: candidates, previous: previous)
    }
}

enum WorkKind: String {
    case research, design, writing, coding, followUp

    init(_ text: String) {
        let request = text.lowercased()
        func matches(_ terms: [String]) -> Bool { terms.contains(where: request.contains) }
        if matches(["조사", "검색", "출처", "리서치", "research", "search", "sources"]) {
            self = .research
        } else if matches(["디자인", "시안", "레이아웃", "화면 설계", "ui 설계", "design", "layout", "mockup", "wireframe"]) {
            self = .design
        } else if matches(["검토", "요약", "리뷰", "번역", "다듬", "review", "summar", "translate"]) {
            self = .writing
        } else if matches(["구현", "개발", "코딩", "코드", "버그", "테스트", "implement", "coding", "code", "fix", "test"]) {
            self = .coding
        } else if matches(["글쓰기", "문장", "문서", "작성", "정리", "write", "writing", "draft", "document"]) {
            self = .writing
        } else { self = .followUp }
    }

    func recommend(among eligible: [Assistant], previous: Assistant? = nil,
                   scores: [Assistant: Double] = [:]) -> Assistant? {
        let order = priority(previous: previous).filter(eligible.contains)
        let comparable = order.compactMap { scores[$0] }
        guard comparable.count >= 2, let highest = comparable.max() else { return order.first }
        return order.first { scores[$0] == highest }
    }

    func priority(previous: Assistant?) -> [Assistant] {
        switch self {
        case .research: return [.gemini, .claude, .codex]
        case .design, .writing: return [.claude, .codex, .gemini]
        case .coding: return [.codex, .claude, .gemini]
        case .followUp:
            let agents: [Assistant] = [.codex, .claude, .gemini]
            guard let previous, agents.contains(previous) else { return agents }
            return [previous] + agents.filter { $0 != previous }
        }
    }
}

// A skill can propose a task. Only the Mac app can claim and run it.
extension Store {
    func propose(id: UUID, project: String, from: Assistant, to: Assistant,
                 group: UUID, text: String) throws -> Job {
        let proposal = Job(id: id.uuidString, project: project, assistant: to, stage: .requested,
                           request: text, delegation: Delegation(from: from, group: group))
        guard from != to, [.codex, .claude].contains(from), !to.personal,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 32768,
              !text.contains("\0") else { throw DashboardError.blocked }
        var result = proposal
        try transaction {
            guard try workspace().includes(project) else { throw DashboardError.blocked }
            if let saved = try job(id.uuidString) {
                guard saved.step == nil, saved.delegation == proposal.delegation, saved.project == project,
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
              saved.stage == .requested, saved.proposal, saved.step == next.step, saved.conversation == next.conversation,
              saved.delegation == next.delegation, saved.project == next.project,
              saved.assistant == next.assistant, saved.request == next.request,
              try workspace().includes(saved.project) else { throw DashboardError.changed }
        if next.stage == .sending { try verifyInputs(next) }
        try save(next)
    }
}
