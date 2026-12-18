import Foundation

extension DemoChecks {
    // The three examples in docs/decisions/0001-execution-tracking.md.
    static func verifyUsage() throws {
        var parent = Job(id: "parent", project: "Notes", assistant: .claude, stage: .finished,
                         usage: Usage(input: 1800, output: 200))
        let child = Job(id: "child", project: "Notes", assistant: .codex, stage: .finished,
                        usage: Usage(input: 2600, output: 400), thread: "worker", turn: "review")
        var repeated = child
        repeated.id = "same-turn-from-cli"
        let direct = UsageLedger([parent, child, repeated])
        try require(direct.entries.count == 2 && UsageTotals(direct.entries).usage?.total == 5000,
                    "R09 separate reports and repeated child notification total 5000")
        parent.usage = Usage(input: 4400, output: 600)
        parent.usageScope = .includes([child.id])
        let inclusive = UsageTotals(UsageLedger([parent, child]).entries)
        try require(inclusive.usage?.total == 5000 && inclusive.included == 1,
                    "R09 parent including child totals 5000")
        parent.usageScope = .unclear([child.id])
        let unknown = UsageTotals(UsageLedger([parent, child]).entries)
        try require(unknown.usage == nil && unknown.unresolved == 2,
                    "R09 unclear coverage remains unconfirmed")
        let missing = Job(project: "Notes", assistant: .gemini, stage: .finished)
        let partial = UsageTotals(UsageLedger([child, missing]).entries)
        try require(partial.missing == 1 && partial.usage?.total == 3000,
                    "R09 unreported usage counted separately")
        let report: Object = ["limitId": "codex", "primary": ["usedPercent": 34, "windowDurationMins": 300]]
        let windows = Limit.codex(["rateLimits": report, "rateLimitsByLimitId": ["codex": report]])
        try require(windows.count == 1 && windows.first?.remaining == 66, "R09 shared quota shown once")
    }
}
