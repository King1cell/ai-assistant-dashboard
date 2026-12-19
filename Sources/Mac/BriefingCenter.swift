import SwiftUI

extension Feed {
    var title: String {
        switch self {
        case .muse: tr("인스타그램·스레드 동향", "Instagram and Threads trends")
        case .instagram: tr("인스타그램 공유 채널", "Instagram shared posts")
        case .mail: "Gmail"
        case .duet: tr("앱스토어·개발 보고서", "App Store and development reports")
        }
    }
}

@Observable @MainActor final class BriefingCenter {
    private var store: Store?
    private(set) var settings = Briefing()
    private(set) var running = false
    private(set) var reading: Feed?
    private(set) var issues = Set<Feed>()
    private(set) var reviewFailed = false
    var hasSources: Bool { !settings.feeds.isEmpty || settings.mail?.enabled == true }

    func open(_ db: Store) throws {
        settings = try db.briefing()
        store = db
    }

    func reviewIfDue(in app: Dashboard, now: Date = Date()) async {
        guard let store, let general = app.general, let review = settings.review,
              now >= review.next, app.idle, !Task.isCancelled else { return }
        running = true
        defer { running = false }
        do {
            guard review.recipient == WebDestination(.dots, identity: app.identity(.dots)) else {
                throw DashboardError.changed
            }
            let row = try store.prepareReview(review, project: general, now: now) {
                Dashboard.matchesEarlierDelivery($0, to: review.recipient)
            }
            settings = try store.briefing()
            guard let row else { return }
            try await app.deliverNews(row, to: review.recipient)
            reviewFailed = try store.job(row.id)?.webDelivery != .received
        } catch {
            reviewFailed = true
        }
    }

    func matches(_ feed: Feed, in app: Dashboard) -> Bool {
        if feed == .mail {
            guard let mail = settings.mail else { return false }
            return mail.recipient == WebDestination(.dots, identity: app.identity(.dots))
        }
        guard let entry = settings.feeds[feed.id] else { return false }
        return entry.source == WebDestination(feed.assistant, identity: app.identity(feed.assistant)) &&
            entry.recipient == WebDestination(.dots, identity: app.identity(.dots))
    }

    func set(_ feed: Feed, enabled: Bool, in app: Dashboard) async {
        guard feed != .mail, !running, let store, let general = app.general else { return }
        running = true
        defer { reading = nil; running = false }
        do {
            var next = settings
            if enabled {
                guard let source = WebDestination(feed.assistant, identity: app.identity(feed.assistant)),
                      let target = WebDestination(.dots, identity: app.identity(.dots)) else {
                    throw DashboardError.blocked
                }
                reading = feed
                let baseline = await EgoSession.converse(source, source: feed.rawValue,
                                                        folder: URL(fileURLWithPath: general))
                try next.connect(feed, source: source, recipient: target, baseline: baseline)
            } else {
                next.feeds[feed.id] = nil
            }
            try store.saveBriefing(next)
            settings = next
            issues.remove(feed)
        } catch {
            issues.insert(feed)
        }
    }

    private func pollMail(in app: Dashboard, store: Store, general: String) async {
        guard var link = settings.mail, link.enabled, app.available else { return }
        do {
            guard matches(.mail, in: app) else { throw DuetMailbox.Issue.recipient }
            reading = .mail
            defer { reading = nil }
            let entries = try await DuetMailbox.read(link, restore: DuetMailbox.backgroundEnabled)
            guard app.available, !Task.isCancelled, matches(.mail, in: app) else { return }
            var next = settings
            var job: Job?
            try store.transaction {
                next = try store.briefing()
                guard next.mail == link else { throw DashboardError.changed }
                if let text = try DuetMail.report(entries, in: store) {
                    let row = try makeJob(text, feed: .mail, general: general, store: store)
                    link.lastJobID = row.id
                    job = row
                }
                link.issue = nil
                link.checked = Date()
                next.mail = link
                try store.saveBriefing(next)
            }
            settings = next
            if let job { reading = nil; try await app.deliverNews(job, to: link.recipient) }
            if let id = link.lastJobID, let last = try store.job(id), last.webDelivery != .received {
                throw DuetMailbox.Issue.delivery
            }
            issues.remove(.mail)
        } catch {
            issues.insert(.mail)
            let issue = error as? DuetMailbox.Issue ?? .delivery
            guard issue != link.issue else { return }
            do {
                try store.transaction {
                    var saved = try store.briefing()
                    guard saved.mail == link else { throw DashboardError.changed }
                    saved.mail?.issue = issue
                    try store.saveBriefing(saved)
                }
                settings.mail?.issue = issue
            } catch { return }
        }
    }

    private func makeJob(_ text: String, feed: Feed, general: String, store: Store) throws -> Job {
        var row = Job(project: general, assistant: .dots, stage: .sending, request: text,
                      profile: feed == .mail ? "Claude Duet · Gmail" : "Ego Lite · Dots",
                      conversation: settings.conversation, automatic: false, webDelivery: .connecting, feed: feed)
        row.created = row.updated
        try store.insert(row)
        return row
    }

    // A feed is read only after explicit opt-in. No history import and no automatic delivery retry.
    func poll(in app: Dashboard, mailOnly: Bool = false) async {
        guard let store, let general = app.general, !running, hasSources,
              app.available else { return }
        running = true
        defer { reading = nil; running = false }
        await pollMail(in: app, store: store, general: general)
        guard !mailOnly else { return }
        for feed in Feed.webSources {
            guard let subscription = settings.feeds[feed.id] else { continue }
            guard app.available, !Task.isCancelled else { return }
            guard matches(feed, in: app) else { issues.insert(feed); continue }
            reading = feed
            defer { reading = nil }
            let result = await EgoSession.converse(subscription.source, source: feed.rawValue,
                                                   after: subscription.cursor, folder: URL(fileURLWithPath: general))
            guard result.status == .read, let messages = result.messages else { issues.insert(feed); continue }
            guard app.available, !Task.isCancelled, matches(feed, in: app) else { return }
            do {
                var next = settings
                let fresh = try next.advance(feed, messages: messages)
                var job: Job?
                try store.transaction {
                    let saved = try store.briefing()
                    guard saved.feeds[feed.id] == subscription else { throw DashboardError.changed }
                    next.review = saved.review
                    let originals = try fresh.filter { try store.claimNews($0.key(for: feed)) }
                    if !originals.isEmpty {
                        let text = originals.map(\.text).joined(separator: "\n\n")
                        job = try makeJob(text, feed: feed, general: general, store: store)
                    }
                    try store.saveBriefing(next)
                }
                settings = next
                issues.remove(feed)
                if let job { reading = nil; try await app.deliverNews(job, to: subscription.recipient) }
            } catch {
                issues.insert(feed)
            }
        }
    }
}
