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
    private(set) var issues = Set<Feed>()
    var hasSources: Bool { !settings.feeds.isEmpty || settings.mail?.enabled == true }
    var showing = false

    func open(_ db: Store, prompt: Bool = true) throws {
        settings = try db.briefing()
        store = db
        if prompt, settings.mail?.enabled == true { DuetMailbox.requestAccess() }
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
        defer { running = false }
        do {
            var next = settings
            if enabled {
                guard let source = WebDestination(feed.assistant, identity: app.identity(feed.assistant)),
                      let target = WebDestination(.dots, identity: app.identity(.dots)) else {
                    throw DashboardError.blocked
                }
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
        guard var link = settings.mail, link.enabled, app.canCompose else { return }
        do {
            guard matches(.mail, in: app) else { throw DuetMailbox.Issue.recipient }
            let entries = try await DuetMailbox.read(link, restore: DuetMailbox.backgroundEnabled)
            guard app.canCompose, !Task.isCancelled, matches(.mail, in: app) else { return }
            var next = settings
            var job: Job?
            try store.transaction {
                guard try store.briefing().mail == link else { throw DashboardError.changed }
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
            if let job { try await app.deliverNews(job, to: link.recipient) }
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
              app.canCompose else { return }
        running = true
        defer { running = false }
        await pollMail(in: app, store: store, general: general)
        guard !mailOnly else { return }
        for feed in Feed.webSources {
            guard let subscription = settings.feeds[feed.id] else { continue }
            guard app.canCompose, !Task.isCancelled else { return }
            guard matches(feed, in: app) else { issues.insert(feed); continue }
            let result = await EgoSession.converse(subscription.source, source: feed.rawValue,
                                                   after: subscription.cursor, folder: URL(fileURLWithPath: general))
            guard result.status == .read, let messages = result.messages else { issues.insert(feed); continue }
            guard app.canCompose, !Task.isCancelled, matches(feed, in: app) else { return }
            do {
                var next = settings
                let fresh = try next.advance(feed, messages: messages)
                var job: Job?
                try store.transaction {
                    guard try store.briefing().feeds[feed.id] == subscription else { throw DashboardError.changed }
                    let originals = try fresh.filter { try store.claimNews($0.key(for: feed)) }
                    if !originals.isEmpty {
                        let text = originals.map(\.text).joined(separator: "\n\n")
                        job = try makeJob(text, feed: feed, general: general, store: store)
                    }
                    try store.saveBriefing(next)
                }
                settings = next
                issues.remove(feed)
                if let job { try await app.deliverNews(job, to: subscription.recipient) }
            } catch {
                issues.insert(feed)
            }
        }
    }
}

struct BriefingPanel: View {
    let state: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var viewingPosts = false

    var body: some View {
        let center = state.briefings
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Avatar(assistant: .dots, picture: state.identity(.dots).avatar)
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.name(.dots)).font(.title2.bold())
                    Text(tr("대표 비서 · 소식 모아보기", "Lead assistant · Inbox")).foregroundStyle(Color.quiet)
                }
                Spacer()
                if center.running { ProgressView().controlSize(.small) }
            }
            Text(tr("앱을 열어 두면 15분마다 확인해요. 연결 이후의 새 소식만 Dots에 원문으로 보내고 일반에 보관해요.",
                    "While open, the app checks every 15 minutes. New items go to Dots in full and are stored in General."))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Feed.webSources) { feed in
                Divider()
                let source = feed.assistant
                let configured = WebDestination(source, identity: state.identity(source)) != nil &&
                    WebDestination(.dots, identity: state.identity(.dots)) != nil
                let entry = center.settings.feeds[feed.id]
                HStack(spacing: 12) {
                    Avatar(assistant: source, picture: state.identity(source).avatar)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.name(source) + " · " + feed.title).font(.headline).lineLimit(2)
                        if center.issues.contains(feed) || (entry != nil && !center.matches(feed, in: state)) {
                            Text(tr("확인 보류 · 대화와 프로필 확인", "Paused · Check conversation and profile"))
                                .foregroundStyle(Color.warning)
                        } else if let entry {
                            Text(tr("마지막 확인 ", "Checked ") + entry.checked.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(Color.quiet)
                        } else {
                            Text(configured ? tr("꺼짐", "Off") : tr("비서 설정에서 대화 주소 연결", "Link a chat in Assistant settings"))
                                .foregroundStyle(Color.quiet)
                        }
                    }
                    Spacer()
                    Toggle(feed.title, isOn: Binding(get: { center.settings.feeds[feed.id] != nil },
                        set: { value in Task { await center.set(feed, enabled: value, in: state) } }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(center.running || (!configured && entry == nil) || state.active != nil)
                }
            }
            Text(tr("새 글을 전달하면 Dots 사용량이 발생할 수 있어요. 대화나 프로필을 바꾼 뒤에는 다시 연결하세요.",
                    "Forwarding may use Dots quota. Reconnect after switching chats or profiles."))
                .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("지금 확인", "Check now")) { Task { await center.poll(in: state) } }
                    .disabled(center.running || !center.hasSources || !state.canCompose)
                if center.matches(.muse, in: state) || center.matches(.instagram, in: state) {
                    Button {
                        viewingPosts = true
                    } label: {
                        Label(tr("공유 게시물", "Shared posts"), systemImage: "photo.stack")
                    }
                    .sheet(isPresented: $viewingPosts) { SharedPosts(state: state) }
                }
                if let job = state.records.first(where: { $0.conversation == center.settings.conversation }) {
                    Button(tr("받은 소식", "View inbox")) { dismiss(); state.showJob(job) }
                }
                Spacer()
                Button(tr("닫기", "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width: 490)
    }
}
