import Foundation

extension DemoChecks {
    static func verifyCoordination() throws {
        let connected: [Assistant] = [.claude, .codex, .gemini]
        let scores: [Assistant: Int] = [.codex: 62, .gemini: 60]
        try require(WorkKind.research.recommend(among: connected, scores: scores) == .codex &&
                    WorkKind.coding.recommend(among: [.gemini], scores: scores) == .gemini,
                    "R10 rank eligible models by benchmark first, skipping unavailable models")
        try require(WorkKind.research.recommend(among: connected, scores: [:]) == .gemini &&
                    WorkKind.writing.recommend(among: connected, scores: [:]) == .claude &&
                    WorkKind.coding.recommend(among: connected, scores: [:]) == .codex,
                    "R10 retain task recommendations without comparable scores")
        try require(ArtificialAnalysis.score(.claude, id: "claude-opus-5", effort: "xhigh") == nil &&
                    ArtificialAnalysis.score(.claude, id: "claude-opus-5", effort: "max") != nil,
                    "R10 no substitution across reasoning efforts")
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
