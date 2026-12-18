import Foundation

extension DemoChecks {
    static func verifyPersonalChat(at root: URL) throws {
        let agent = Identity(address: "https://muse.ai/", egoProfile: "Example")
        let lead = Identity(address: "https://chatgpt.com/dots/example~individual")
        guard let muse = WebDestination(.muse, identity: agent),
              let dots = WebDestination(.dots, identity: lead) else { throw Failure.unmet("R22 chat destination") }
        try require(muse.profile == "Example" && WebDestination(.muse, identity: Identity()) == nil &&
                    WebDestination(.dots, identity: Identity()) == nil &&
                    WebDestination(.dots, identity: agent) == nil &&
                    WebDestination(.duet, identity: Identity()) == nil, "R23 exact profile and specific chat only")

        var web = Job(project: root.path, assistant: .muse, stage: .sending, request: "Example", webDelivery: .connecting)
        web.applyWebReceipt(WebReceipt(status: .uncertain))
        try require(web.stage == .uncertain && web.result == nil, "R23 cannot confirm a lost response")
        web.applyWebReceipt(WebReceipt(status: .received, answer: "Confirmed"))
        let db = try Store(directory: root.appendingPathComponent("personal"))
        try db.insert(web)
        let reopened = try Store(directory: root.appendingPathComponent("personal"))
        try require(try reopened.job(web.id)?.result == "Confirmed" && web.stage == .finished && web.usage == nil,
                    "R22 received response persists without fabricating token usage")

        var inbox = Briefing()
        let old = WebMessage(id: "existing", text: "Instagram trend from yesterday", author: "assistant")
        let shared = WebMessage(id: "post", text: "https://www.instagram.com/p/example/", author: "user")
        let news = WebMessage(id: "news", text: "Threads trends\nOriginal content", author: "assistant")
        let privateNote = WebMessage(id: "unrelated", text: "Personal notes", author: "assistant")
        let report = WebMessage(id: "report", text: "앱스토어 보고서", author: "assistant")
        try inbox.connect(.muse, source: muse, recipient: dots, baseline: WebReceipt(status: .read, messages: [old]))
        try require(try inbox.advance(.muse, messages: [old, shared, news, news, privateNote]) == [shared, news],
                    "R24 new shared posts and trend reports only, original content once")
        try require(Feed.duet.accepts(report) && !Feed.duet.accepts(privateNote) &&
                    !Feed.muse.accepts(report) && Feed.instagram.accepts(shared),
                    "R24 separate social and development sources")
        try db.saveBriefing(inbox)
        try require(try reopened.briefing().feeds[Feed.muse.id]?.cursor == privateNote.id &&
                    db.claimNews(news.key(for: .muse)) && !reopened.claimNews(news.key(for: .muse)),
                    "R24 no duplicate forwarding after reopening")
    }
}
