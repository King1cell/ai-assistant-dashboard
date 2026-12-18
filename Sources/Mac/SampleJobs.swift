import Foundation

extension Dashboard {

    static var sampleJobs: [Job] {
        let minute: TimeInterval = 60
        return [
            Job(id: "sample-1", project: "Studio", assistant: .codex, stage: .finished,
                updated: Date().addingTimeInterval(-4 * minute), model: "Codex",
                request: tr("주간 회의록 정리", "Weekly meeting notes"),
                attachment: "meeting.md",
                result: tr("- [ ] **목요일** · 온보딩 문구 확정\n- [ ] **금요일** · 아이콘 시안 공유",
                           "Thursday · Product\nFinalize onboarding copy\n\nFriday · Design\nShare icon drafts"),
                usage: Usage(input: 1640, output: 126, cached: 768), automatic: true),
            Job(id: "sample-follow-up", project: "Studio", assistant: .claude, stage: .finished,
                updated: Date().addingTimeInterval(-2 * minute), model: "Claude",
                request: tr("팀에 공유할 문장으로 다듬어 줘", "Rewrite this for the team."),
                result: tr("목요일까지 온보딩 문구를 확정하고, 금요일에는 아이콘 시안을 공유해 주세요.",
                           "Please finalize the onboarding copy by Thursday and share the icon drafts on Friday."),
                usage: Usage(input: 832, output: 84, cached: 128), conversation: "sample-1", automatic: true),
            Job(id: "sample-2", project: "Studio", assistant: .claude, stage: .running,
                updated: Date().addingTimeInterval(-minute), thread: "sample",
                cursor: Cursor(file: 0, modified: Date())),
            Job(id: "sample-3", project: "Studio", assistant: .muse, stage: .prepared,
                updated: Date().addingTimeInterval(-32 * minute),
                request: tr("생산성 앱 디자인 사례 조사", "Research productivity app design")),
            Job(id: "sample-4", project: "Studio", assistant: .duet, stage: .finished,
                updated: Date().addingTimeInterval(-95 * minute),
                request: tr("다음 회의 안건 정리", "Draft the next meeting agenda"),
                result: tr("1. 설문 결과 공유\n2. 결제 방식 논의", "1. Review survey results\n2. Discuss payment options"))
        ]
    }
}
