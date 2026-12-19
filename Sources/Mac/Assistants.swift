import SwiftUI

struct Connections: View {
    let state: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Assistant?

    var body: some View {
        let center = state.briefings
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(tr("비서 연결", "Connections")).font(.title2.bold())
                Spacer()
                Button(tr("완료", "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ForEach([Assistant.dots, .muse, .duet]) { agent in
                let identity = state.identity(agent)
                HStack(spacing: 12) {
                    Image(systemName: agent.symbol).frame(width: 22).foregroundStyle(Color.brand)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.name(agent)).font(.headline).lineLimit(1)
                        Text(connection(agent, identity)).font(.callout).foregroundStyle(Color.quiet).lineLimit(1)
                    }
                    Spacer()
                    if agent.browserChat {
                        Button(tr("편집", "Edit")) { editing = agent }
                            .disabled(!state.idle || state.syncing.contains(agent))
                    } else if DuetApp.installed() != nil {
                        Button(tr("Duet 열기", "Open Duet")) {
                            Task {
                                if await DuetApp.installed()?.open() != true {
                                    state.notice = tr("Duet을 열 수 없어요.", "Could not open Duet.")
                                }
                            }
                        }
                    }
                }
            }
            Divider()
            Text(tr(state.name(.dots) + "에게 자동 전달", "Forward to " + state.name(.dots))).font(.headline)
            ForEach(Feed.webSources.filter { $0 != .duet || center.settings.feeds[$0.id] != nil }) { feed in
                let entry = center.settings.feeds[feed.id]
                HStack {
                    Text(feed.title)
                    Spacer()
                    if center.issues.contains(feed) || (entry != nil && !center.matches(feed, in: state)) {
                        Text(tr("연결 확인", "Check link")).foregroundStyle(Color.warning)
                    } else if let entry {
                        Text(entry.checked, style: .time).foregroundStyle(Color.quiet)
                    }
                    Toggle(feed.title, isOn: Binding(get: { center.settings.feeds[feed.id] != nil },
                        set: { enabled in Task { await center.set(feed, enabled: enabled, in: state) } }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(!state.idle || (entry == nil && (!linked(feed.assistant) || !linked(.dots))))
                }
            }
            HStack {
                Text("Duet · Gmail")
                Spacer()
                if center.settings.mail?.enabled == true {
                    if !DuetMailbox.hasAccess {
                        Button(tr("손쉬운 사용 권한", "Accessibility access")) { DuetMailbox.requestAccess() }
                    } else if let problem = center.mailProblem(in: state) {
                        Text(problem).foregroundStyle(Color.warning)
                    } else if let checked = center.settings.mail?.checked {
                        Text(checked, style: .time).foregroundStyle(Color.quiet)
                    } else {
                        Text(tr("확인 대기", "Pending"))
                    }
                } else {
                    Text(tr("꺼짐", "Off")).foregroundStyle(Color.secondary)
                }
            }
            Divider()
            HStack {
                Text(tr("새 소식만 15분마다 확인", "New items only · Every 15 minutes")).foregroundStyle(Color.quiet)
                Spacer()
                Button(tr("지금 확인", "Check now")) { Task { await center.poll(in: state) } }
                    .disabled(!state.idle || !center.hasSources)
            }
        }
        .padding(24).frame(width: 420).background(Color.surface)
        .sheet(item: $editing) { LinkEditor(state: state, agent: $0) }
    }

    private func linked(_ agent: Assistant) -> Bool {
        let link = WebDestination(agent, identity: state.identity(agent))
        return link != nil && (agent != .dots || link?.profile != nil) && LocalTool.egoBrowser != nil
    }

    private func connection(_ agent: Assistant, _ identity: Identity) -> String {
        if agent == .duet {
            return DuetApp.installed().map { "Claude Duet · " + $0.version } ?? tr("앱 미설치", "App missing")
        }
        guard linked(agent) else { return tr("연결 필요", "Link required") }
        return agent.id + " · " + (identity.browserProfile ?? "")
    }
}

private struct LinkEditor: View {
    let state: Dashboard
    let agent: Assistant
    @State private var draft: Identity
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(state: Dashboard, agent: Assistant) {
        self.state = state
        self.agent = agent
        _draft = State(initialValue: state.identity(agent))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(agent.id).font(.title2.bold())
            Text(tr("기존 대화 주소", "Conversation URL")).font(.headline)
            TextField("https://…", text: $draft.address)
            Text(tr("에고라이트 프로필", "Ego Lite profile")).font(.headline)
            TextField(tr("프로필 이름", "Profile name"), text: Binding(
                get: { draft.egoProfile ?? "" }, set: { draft.egoProfile = $0 }))
            Toggle(tr("원본 프로필 동기화", "Sync original profile"), isOn: Binding(
                get: { draft.syncProfile == true }, set: { draft.syncProfile = $0 }))
            if draft.syncProfile != true {
                TextField(tr("이름", "Name"), text: $draft.name)
            }
            if failed {
                Text(tr("대화 주소와 프로필을 확인하세요.", "Check the link and profile.")).foregroundStyle(Color.warning)
            } else if draft.address != state.identity(agent).address || draft.browserProfile != state.identity(agent).browserProfile {
                Text(tr("연결을 바꾸면 자동 전달을 다시 설정해야 해요.", "Reconnect forwarding after changing the link."))
                    .foregroundStyle(Color.quiet)
            }
            HStack {
                Spacer()
                Button(tr("취소", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("저장", "Save")) {
                    draft.address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    do {
                        guard WebDestination(agent, identity: draft)?.profile != nil else { throw DashboardError.blocked }
                        try state.saveIdentity(draft, for: agent)
                        dismiss()
                    } catch { failed = true }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 400)
        .onAppear { state.editingProfile = true }
        .onDisappear {
            state.editingProfile = false
            Task { await state.syncProfiles() }
        }
    }
}

extension BriefingCenter {
    func mailProblem(in state: Dashboard) -> String? {
        guard let mail = settings.mail, mail.enabled else { return nil }
        guard matches(.mail, in: state) else { return tr("연결 확인", "Check link") }
        guard DuetMailbox.hasAccess else { return tr("권한 필요", "Permission needed") }
        switch mail.issue {
        case .permission: return tr("권한 필요", "Permission needed")
        case .app: return tr("앱 확인", "Check app")
        case .window: return tr("전용 창 확인", "Check channel")
        case .format: return tr("양식 확인", "Check format")
        case .recipient: return tr("받는 비서 확인", "Check recipient")
        case .delivery: return tr("전달 확인", "Check delivery")
        case nil: return nil
        }
    }
}
