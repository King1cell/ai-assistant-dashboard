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
        let setup = WebMessage(id: "setup", text: "인스타그램 트렌드 조사 예약\n예약된 작업 보기", author: "assistant")
        let daily = WebMessage(id: "daily", text: "[아침 브리핑] 인스타그램·스레드 최신 트렌드\nhttps://www.instagram.com/reel/example/", author: "assistant")
        try require(try inbox.advance(.muse, messages: [setup, daily, daily]) == [daily],
                    "R25 forward one new morning original with links, skip the schedule card")
        let posts = SocialPost.collect(["https://instagram.com/p/sample/?share=test",
                                        "https://www.instagram.com/p/sample/", daily.text,
                                        "https://www.threads.net/@example/post/demo", "https://example.org/unrelated"])
        try require(posts.map(\.url.absoluteString) == ["https://www.instagram.com/p/sample/",
                            "https://www.instagram.com/reel/example/", "https://www.threads.com/@example/post/demo"],
                    "R26 photo, reel and Threads post links without tracking or duplicates")

        let messages = [
            "TEST|건의|0000000000000001|즐겨찾기 추가 요청",
            "TEST|문의|0000000000000002|언어 변경 방법 문의",
            "TEST|애플|0000000000000003|스토어 지표 보고서 발행",
            "TEST|일반|0000000000000004|뉴스레터 도착",
            "TEST|일반|0000000000000005|인증번호 123456",
            "TEST|일반|0000000000000006|기밀 자료",
            "TEST|일반|0000000000000007|민감정보 포함",
            "OTHER|일반|0000000000000008|다른 채널"
        ].compactMap { DuetMail(line: $0, tag: "TEST") }
        let digest = try DuetMail.report(messages, in: db) ?? ""
        try require(digest.contains("새 메일 7건") && digest.contains("앱 건의 1건\n• 즐겨찾기 추가 요청") &&
                    digest.contains("앱 문의 1건\n• 언어 변경 방법 문의") &&
                    digest.contains("애플 보고서 1건\n• 스토어 지표 보고서 발행") &&
                    digest.contains("기타 메일 4건\n• 뉴스레터 도착") &&
                    !["000000000000", "123456", "기밀 자료", "민감정보 포함", "다른 채널"].contains(where: digest.contains),
                    "R29 group all new mail without identifiers, codes or sensitive contents")
        try require(try DuetMail.report([], in: db) == nil && DuetMail.report(messages, in: reopened) == nil,
                    "R29 no report for an empty hour or previously delivered messages")

        let resting = AvatarPose.idle
        let working = AvatarPose.working
        try require(resting.row != working.row &&
                    AvatarPose.frame(at: 0, durations: resting.milliseconds) !=
                    AvatarPose.frame(at: 400, durations: resting.milliseconds),
                    "R27 separate idle and work poses with changing idle frames")
        var linked = lead
        linked.syncProfile = true
        let updated = RemoteProfile(name: "Example", instructions: "Short answers", digest: "new", video: false)
        let latest = try updated.merged(into: linked, for: .dots, expected: linked, thumbnail: Data([1]))
        try require(latest.name == "Example" && latest.instructions == "Short answers" &&
                    latest.avatar != nil && WebDestination(.dots, identity: latest) == dots,
                    "R28 update display fields without changing the connection")
        var edited = linked
        edited.name = "Edited locally"
        var disabled = linked
        disabled.syncProfile = false
        var moved = linked
        moved.address = "https://chatgpt.com/dots/other"
        try require([edited, disabled, moved].allSatisfy { current in
            (try? updated.merged(into: current, for: .dots, expected: linked, thumbnail: Data([1]))) == nil
        } && (try? updated.merged(into: disabled, for: .dots, expected: disabled, thumbnail: Data([1]))) == nil,
            "R28 ignore stale results, disconnected profiles and unsaved changes")
        try require((try? updated.merged(into: linked, for: .dots, expected: linked, thumbnail: nil)) == nil,
                    "R28 missing avatar keeps the last complete profile")
    }
}
