import Foundation

extension DemoChecks {
    static func verifyDailyReview(at root: URL) throws {
        let directory = root.appendingPathComponent("review")
        let db = try Store(directory: directory)
        let identity = Identity(address: "https://chatgpt.com/dots/example", egoProfile: "Example")
        guard let lead = WebDestination(.dots, identity: identity),
              let end = ISO8601DateFormatter().date(from: "2026-12-20T12:00:00Z") else {
            throw Failure.unmet("review fixture")
        }
        try db.saveIdentities([Assistant.dots.id: identity])
        let review = DailyReview(recipient: lead, next: DailyReview.nextEvening(after: end.addingTimeInterval(-60)))
        try db.saveBriefing(Briefing(review: review))
        func report(_ text: String, feed: Feed, seconds: TimeInterval) -> Job {
            var job = Job(project: root.path, assistant: .dots, stage: .finished,
                          updated: end.addingTimeInterval(seconds), request: text, webDelivery: .received, feed: feed)
            job.leadFingerprint = lead.fingerprint(for: job.id)
            return job
        }
        try db.insert(report("검색 기능 건의", feed: .mail, seconds: -86400))
        try db.insert(report("인스타그램 동향", feed: .muse, seconds: -60))
        try db.insert(report("이전 복기 대상", feed: .mail, seconds: -86401))
        try db.insert(report("다음 복기 대상", feed: .instagram, seconds: 0))
        var failed = report("미확인 전달", feed: .mail, seconds: -3)
        failed.stage = .uncertain
        failed.webDelivery = .unconfirmed
        try db.insert(failed)
        var other = report("다른 대화", feed: .instagram, seconds: -4)
        other.leadFingerprint = nil
        try db.insert(other)
        var task = Job(project: root.path, assistant: .muse, stage: .finished, updated: end.addingTimeInterval(-1),
                       request: "원래 작업", result: "자료 두 건 비교 완료",
                       delegation: Delegation(from: .dots, group: UUID()), webDelivery: .received)
        task.leadFingerprint = lead.fingerprint(for: task.id)
        try db.insert(task)
        func prepare(_ store: Store, _ time: Date) throws -> Job? {
            try store.prepareReview(review, project: root.path, now: time, matchesEarlierDelivery: { _ in false })
        }
        try require(try prepare(db, end.addingTimeInterval(-1)) == nil, "No review before 21:00 KST")
        guard let row = try prepare(db, end), let text = row.request else { throw Failure.unmet("Missing daily review") }
        try require(row.reviewThrough == end && text.contains("검색 기능 건의") && text.contains("인스타그램 동향") &&
                    text.contains("자료 두 건 비교 완료") && text.contains("내일 할 일"),
                    "21:00 KST review covers mail, Muse, delegation results and tomorrow's actions")
        try require(!text.contains("복기 대상") && !text.contains("미확인 전달") && !text.contains("다른 대화") &&
                    !text.contains("원래 작업"), "Only the last 24 hours of confirmed items for this lead")
        let reopened = try Store(directory: directory)
        try require(try prepare(reopened, end.addingTimeInterval(900)) == nil &&
                    reopened.briefing().review?.next == end.addingTimeInterval(86400),
                    "One review per evening across background checks and restarts")
        guard let next = try reopened.briefing().review,
              let empty = try reopened.prepareReview(next, project: root.path, now: end.addingTimeInterval(2 * 86400 + 900),
                                                     matchesEarlierDelivery: { _ in false }) else {
            throw Failure.unmet("Missing empty evening")
        }
        try require(empty.reviewThrough == end.addingTimeInterval(2 * 86400) &&
                    empty.request?.contains("한 줄") == true, "After sleep report only the latest empty evening in one line")
    }
}
