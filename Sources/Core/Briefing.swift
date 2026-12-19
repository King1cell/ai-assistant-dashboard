import Foundation
import CryptoKit

enum Feed: String, Codable, CaseIterable, Identifiable {
    case muse, instagram, duet, mail
    static let webSources = allCases.filter { $0 != .mail }
    var id: String { rawValue }
    var assistant: Assistant { self == .duet || self == .mail ? .duet : .muse }

    func accepts(_ message: WebMessage) -> Bool {
        guard self != .mail else { return false }
        let text = message.text.lowercased()
        func mentions(_ terms: [String]) -> Bool { terms.contains(where: text.contains) }
        if self == .duet {
            return message.author == "assistant" && mentions(["보고서", "리포트", "report"]) &&
                mentions(["앱스토어", "앱 스토어", "app store", "개발", "development"])
        }
        let post = text.contains(#/https:\/\/([\w-]+\.)?(instagram\.com|threads\.(net|com))\/(p|reels?|share|stories|@[^\/\s]+\/post)\//#)
        if message.author == "user" { return post }
        guard message.author == "assistant" else { return false }
        if text.hasPrefix("[아침 브리핑]") { return self == .muse }
        if mentions(["예약된 작업 보기", "view scheduled task"]) { return false }
        return post ||
            ((self == .instagram || mentions(["인스타", "스레드", "쓰레드", "instagram", "threads"])) &&
                mentions(["트렌드", "동향", "최신", "인기", "소식", "브리핑", "trend", "latest", "briefing"]))
    }
}

struct Subscription: Codable, Equatable {
    let source: WebDestination
    let recipient: WebDestination
    var cursor: String
    var checked: Date
}

struct Briefing: Codable {
    var mail: DuetMailLink?
    var review: DailyReview?
    var feeds: [String: Subscription] = [:]
    var conversation = "feed-" + UUID().uuidString

    mutating func connect(_ feed: Feed, source: WebDestination, recipient: WebDestination,
                          baseline: WebReceipt) throws {
        guard feed != .mail, baseline.status == .read, let last = baseline.messages?.last, !last.id.isEmpty,
              source.service == (feed == .duet ? .duet : .muse), recipient.service == .dots else {
            throw DashboardError.blocked
        }
        feeds[feed.id] = Subscription(source: source, recipient: recipient, cursor: last.id, checked: Date())
    }

    mutating func advance(_ feed: Feed, messages: [WebMessage]) throws -> [WebMessage] {
        guard var subscription = feeds[feed.id] else { throw DashboardError.changed }
        var seen: Set<String> = [subscription.cursor]
        let fresh = messages.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        if let last = fresh.last { subscription.cursor = last.id }
        subscription.checked = Date()
        feeds[feed.id] = subscription
        return fresh.filter(feed.accepts)
    }
}

extension WebMessage {
    func key(for feed: Feed) -> String {
        Self.key(for: feed, id: id)
    }

    static func key(for feed: Feed, id: String) -> String {
        let bytes = Data((feed.assistant.id + ":" + id).utf8)
        return "news-" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}
