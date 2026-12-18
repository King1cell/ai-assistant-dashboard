import Foundation

extension DemoChecks {
    static func verifyCoordination() throws {
        let connected: [Assistant] = [.claude, .codex, .gemini]
        let scores: [Assistant: Double] = [.codex: 62, .gemini: 60]
        try require(WorkKind.research.recommend(among: connected, scores: scores) == .codex &&
                    WorkKind.coding.recommend(among: [.gemini], scores: scores) == .gemini,
                    "R10 rank eligible models by benchmark first, skipping unavailable models")
        try require(WorkKind.research.recommend(among: connected, scores: [:]) == .gemini &&
                    WorkKind.writing.recommend(among: connected, scores: [:]) == .claude &&
                    WorkKind.coding.recommend(among: connected, scores: [:]) == .codex,
                    "R10 retain task recommendations without comparable scores")
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let claude = CommandReview(assistant: .claude, folder: folder, executable: folder.appendingPathComponent("claude"),
                                   model: "claude-opus-5", effort: "xhigh", settings: Data(), subscription: "Claude")
        let models: [Assistant: ModelSettings] = [
            .codex: ModelSettings(codex: ["model": "gpt-6.3-astra", "model_reasoning_effort": "xhigh"]),
            .claude: ModelSettings(claude)
        ]
        let first = BenchmarkBoard(scores: ["gpt-6-3-astra@xhigh": 71.5, "claude-opus-5@xhigh": 70])
        let second = BenchmarkBoard(scores: ["gpt-6-3-astra@xhigh": 80, "claude-opus-5@xhigh": 81.5])
        var data = BenchmarkSet(boards: [.artificialAnalysis: second, .benchLeader: first, .search: first,
                                          .webdev: second, .text: first])
        func lead(_ task: String) -> Assistant? {
            let kind = WorkKind.deliverable(task)
            return kind.recommend(among: connected, scores: data.comparison(kind, candidates: models)?.scores ?? [:])
        }
        try require(lead("코드 작성") == .claude && lead("자료 조사") == .codex &&
                    lead("UI 디자인") == .claude && lead("문서 작성") == .codex,
                    "R10 separate coding, research, UI design and writing benchmarks")
        data.boards[.artificialAnalysis]?.scores = ["gpt-6-3-astra@xhigh": 90, "claude-opus-5@max": 91]
        data.boards[.search] = data.boards[.artificialAnalysis]
        try require(data.comparison(.coding, candidates: models)?.source == .benchLeader &&
                    lead("자료 조사") == .gemini,
                    "R10 no substitution across efforts, use coding fallback or task order with fewer than two matches")
        let run = UUID()
        let request = LeadRequest(id: run, leader: .codex, helpers: [.claude, .gemini])
        let design = Assignment(agent: .claude, task: "화면 설계", reason: "디자인 검토")
        let research = Assignment(agent: .gemini, task: "공식 자료 조사", reason: "출처 확인")
        let social = Assignment(agent: .muse, task: "트렌드 조사", reason: "소셜 동향")
        func reply(_ assignments: [Assignment]) throws -> String {
            let data = try JSONEncoder().encode(assignments)
            return #"{"dashboard":"\#(run)","assignments":\#(String(decoding: data, as: UTF8.self))}"#
        }
        try require(try request.assignments(in: "검토를 마쳤습니다.").isEmpty,
                    "R10 a direct answer requires no extra run")
        try require(try request.assignments(in: reply([research, design])) == [research, design],
                    "R10 the lead can assign research and design to two different assistants")
        let optedIn = LeadRequest(id: run, leader: .codex, helpers: [.claude, .gemini, .muse])
        let personal = try reply([social])
        try require(try optedIn.assignments(in: personal) == [social] &&
                    (try? request.assignments(in: personal)) == nil,
                    "R10 a personal assistant requires consent for this request")
        let tooMany = try reply([research, design, social])
        let repeated = try reply([research, research])
        try require((try? optedIn.assignments(in: tooMany)) == nil &&
                    (try? request.assignments(in: repeated)) == nil,
                    "R10 no third helper or duplicate assignment")
        let empty = Limit(assistant: .claude, minutes: 300, remaining: 0, resets: .distantFuture)
        let weekly = Limit(assistant: .claude, minutes: 10080, remaining: 75)
        try require(Limit.allowance([empty, weekly]) == 0 && Limit.allowance([]) == nil,
                    "R10 exhausted and unknown allowances cannot authorize a handoff")
    }
}
