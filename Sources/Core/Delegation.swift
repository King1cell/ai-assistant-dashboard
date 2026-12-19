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

enum WorkKind: String, CaseIterable {
    case research, design, writing, coding, reasoning, agentic, longContext, knowledge, vision, followUp

    init(_ text: String) { self = Self.deliverable(text) }

    // The last specific deliverable wins. A generic verb alone shouldn't turn "write code" into prose.
    private static let terms: [(WorkKind, [String])] = [
        (.research, ["조사", "검색", "출처", "리서치", "research", "search", "sources"]),
        (.writing, ["글쓰기", "설계", "기획", "보고서", "검토", "리뷰", "요약", "정리", "번역", "다듬", "문서 작성",
                    "review", "summar", "translate", "draft", "writing", "write a report"]),
        (.coding, ["구현", "개발", "수정", "버그", "테스트", "코딩", "코드 작성", "코드를 작성", "코드 리뷰",
                   "coding", "implement", "debug", "fix", "write code", "code review"]),
        (.design, ["디자인", "시안", "레이아웃", "화면 설계", "ui 설계", "ui/ux", "웹 디자인", "design", "layout", "mockup", "wireframe"]),
        (.reasoning, ["추론", "논리 문제", "논리 퍼즐", "논리 분석", "수학 문제", "증명", "reasoning", "logic puzzle", "deduce", "prove "]),
        (.agentic, ["도구 사용", "도구를 사용", "도구 호출", "도구 실행", "자동화", "브라우저 조작", "에이전트 작업",
                    "tool use", "use tools", "tool call", "automate", "automation", "browser control"]),
        (.knowledge, ["지식", "상식", "개념 설명", "개념을 설명", "정의해", "knowledge", "trivia", "explain the concept"]),
        (.longContext, ["장문", "긴 문서", "긴 글", "긴 보고서", "대용량 문서", "전체 문서", "긴 대화", "long context",
                        "long-context", "long document", "long report", "long text"]),
        (.vision, ["이미지 분석", "이미지를 분석", "사진 분석", "사진을 분석", "스크린샷", "화면 캡처", "이미지 판독",
                   "이미지에서", "사진에서", "이미지 인식", "ocr", "screenshot", "image analysis", "analyze the image", "analyze this image"])
    ]

    static func deliverable(_ text: String) -> WorkKind {
        // Ignore tool prohibitions when interpreting the task. Send the original request unchanged.
        let request = text.lowercased().replacingOccurrences(
            of: #"(?:도구(?:를)?\s*(?:사용|호출|실행)[^.!?\n]{0,22}?(?:금지|없이|하지\s*마|하지\s*말|하지\s*않)|(?:do not|don't|never)\s+use tools|no tool use)"#,
            with: " ", options: .regularExpression)
        var best: (kind: WorkKind, word: String, end: String.Index)?
        for (kind, words) in terms {
            for word in words {
                guard let match = request.range(of: word, options: .backwards) else { continue }
                // Long documents and visual inputs keep their specialist for a plain summary or review.
                if let best, best.end > match.upperBound {
                    let inputType = kind == .longContext || kind == .vision
                    guard inputType, ["검토", "리뷰", "요약", "정리", "summar", "review"].contains(best.word) else { continue }
                }
                best = (kind, word, match.upperBound)
            }
        }
        if let best { return best.kind }
        if request.range(of: #"\btests?\b|\bcode\b|코드"#, options: .regularExpression) != nil { return .coding }
        if ["문장", "문서", "작성", "write", "document"].contains(where: request.contains) { return .writing }
        return .followUp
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
        case .research, .knowledge, .vision: return [.gemini, .claude, .codex]
        case .design, .writing, .longContext, .reasoning: return [.claude, .codex, .gemini]
        case .coding, .agentic: return [.codex, .claude, .gemini]
        case .followUp:
            let agents: [Assistant] = [.codex, .claude, .gemini]
            guard let previous, agents.contains(previous) else { return agents }
            return [previous] + agents.filter { $0 != previous }
        }
    }
}

// A skill can propose a task. Only the Mac app can claim and run it.
enum RelayApproval: String, Codable {
    case queued, preparing
}

enum RelayDecision {
    case pending, approved, declined

    func apply(to job: inout Job) {
        switch self {
        case .pending: break
        case .approved: job.relayApproval = .queued
        case .declined: job.stage = .stopped
        }
    }
}

extension Store {
    // Only a queued grant can be claimed. A crash or failed check must not retry it.
    func takeRelay(_ row: Job) throws -> Job {
        var claimed = row
        try transaction {
            guard row.relayApproval == .queued, row.stage == .requested,
                  row.delegation != nil, row.step == nil, row.relayRoute != nil || row.relayTarget != nil,
                  try workspace().includes(row.project), try job(row.id) == row else { throw DashboardError.changed }
            claimed.relayApproval = .preparing
            try save(claimed)
        }
        return claimed
    }

    func holdRelay(_ id: String) throws {
        try transaction {
            guard var row = try job(id), row.stage == .requested, row.relayApproval == .preparing else { return }
            row.created = row.started
            row.stage = .stopped
            row.relayApproval = nil
            row.updated = Date()
            try save(row)
        }
    }

    func relayBatch(_ id: UUID, project: String) throws -> [Job] {
        try jobs().filter { $0.project == project && $0.delegation?.group == id && $0.relayTarget != nil }
            .sorted { $0.id < $1.id }
    }

    // The desktop owns workspace settings. Deliver the first project with its request
    // so a second writer never replaces the user's current selection or observation flags.
    func insertRelay(_ job: Job, connect: Bool) throws -> Job {
        var row = job
        if try !workspace().includes(row.project) {
            guard connect, row.relayRoute != nil || row.relayTarget != nil else { throw DashboardError.blocked }
            if row.stage == .requested { row.relayConnect = true }
        }
        try insert(row)
        return row
    }

    func receiveProjects(in current: Workspace) throws -> Workspace {
        var next = current
        try transaction {
            for var row in try jobs() where row.relayConnect == true {
                if row.stage == .requested, row.delegation != nil, row.step == nil,
                   row.relayRoute != nil || row.relayTarget != nil {
                    next.add(row.project, observing: false)
                }
                row.relayConnect = nil
                try save(row)
            }
            if next.projects != current.projects { try save(next) }
        }
        return next
    }

    func propose(id: UUID, project: String, from: Assistant, to: Assistant,
                 group: UUID, text: String, pick: RelayPick? = nil, decision: RelayDecision = .pending,
                 connect: Bool = false) throws -> Job {
        var proposal = Job(id: id.uuidString, project: project, assistant: to, stage: .requested,
                           request: text, delegation: Delegation(from: from, group: group))
        if let pick {
            guard pick.target == to, pick.choice == nil || pick.choice?.agent == to else { throw DashboardError.changed }
            try pick.choice?.validate(for: to)
            proposal.choice = pick.choice
            proposal.relayRoute = pick.route
            proposal.automatic = true
            proposal.relayAccount = pick.binding
            decision.apply(to: &proposal)
        }
        guard from != to, PlanAccess.agents.contains(from), !to.personal,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 32768,
              !text.contains("\0") else { throw DashboardError.blocked }
        var result = proposal
        try transaction {
            if let saved = try job(id.uuidString) {
                guard try workspace().includes(project) || saved.relayConnect == true,
                      saved.step == nil, saved.delegation == proposal.delegation, saved.project == project,
                      saved.assistant == to, (saved.relayRoute != nil) == (pick != nil), saved.request == text else { throw DashboardError.changed }
                result = saved
            } else {
                try reserve(id)
                result = try insertRelay(proposal, connect: connect)
            }
        }
        return result
    }

    func confirm(_ next: Job) throws {
        guard [.sending, .stopped].contains(next.stage), let saved = try job(next.id),
              saved.stage == .requested, saved.proposal, saved.step == next.step, saved.conversation == next.conversation,
              saved.delegation == next.delegation, saved.project == next.project,
              saved.assistant == next.assistant, saved.request == next.request,
              saved.choice == next.choice, saved.relayRoute == next.relayRoute, saved.relayTarget == next.relayTarget,
              saved.webFingerprint == next.webFingerprint, saved.leadFingerprint == next.leadFingerprint,
              saved.relayAccount == next.relayAccount,
              try workspace().includes(saved.project) || (next.stage == .stopped && saved.relayConnect == true)
        else { throw DashboardError.changed }
        if next.stage == .sending { try verifyInputs(next) }
        var confirmed = next
        confirmed.relayApproval = nil
        confirmed.relayConnect = nil
        try save(confirmed)
    }
}
