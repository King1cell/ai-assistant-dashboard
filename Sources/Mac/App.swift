import SwiftUI

@main enum DashboardLaunch {
    @MainActor static func main() async {
        signal(SIGPIPE, SIG_IGN)
        let work = Bundle.main.bundleURL.deletingLastPathComponent()
        let base = work.deletingLastPathComponent()
        let local = work.lastPathComponent == "work" && base.lastPathComponent == ".codex"
        if local {
            setenv("TMPDIR", base.appendingPathComponent("tmp").path, 1)
            setenv("XDG_CACHE_HOME", base.appendingPathComponent("cache").path, 1)
        }
        if CommandLine.arguments.dropFirst() == ["--check-duet-mail"] {
            guard local, DuetMailbox.backgroundEnabled else { return }
            // The foreground app already owns polling and delivery when it is running.
            guard let id = Bundle.main.bundleIdentifier,
                  !NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
                      $0.processIdentifier != getpid() && $0.activationPolicy == .regular
                  }) else { return }
            do {
                try await Dashboard().checkMailOnce(at: work)
            } catch { exit(1) }
            return
        }
        DashboardApp.main()
    }
}

private final class ServiceDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct DashboardApp: App {
    @NSApplicationDelegateAdaptor(ServiceDelegate.self) private var delegate
    @State private var dashboard = Dashboard()
    @State private var settings = false

    var body: some Scene {
        Window("Moa", id: "dashboard") {
            RootView(state: dashboard, settings: $settings)
                .task {
                    let work = Bundle.main.bundleURL.deletingLastPathComponent()
                    guard work.lastPathComponent == "work", work.deletingLastPathComponent().lastPathComponent == ".codex" else {
                        dashboard.notice = tr("빌드한 프로젝트 폴더에서 실행해 주세요.", "Open Moa in its build folder.")
                        return
                    }
                    await dashboard.start(at: work)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(tr("비서 연결…", "Connections…")) { settings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

struct RootView: View {
    let state: Dashboard
    @Binding var settings: Bool

    private func route(_ job: Job) -> String {
        let recipient = state.name(job.assistant)
        guard let sender = job.feed?.assistant ?? job.delegation?.from else { return recipient }
        return state.name(sender) + " → " + recipient
    }

    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
                Text("Moa").font(.system(size: 23, weight: .semibold, design: .rounded))
                Spacer()
                if state.briefings.reading != nil || state.current != nil {
                    Text(state.permission != nil ? tr("승인 대기", "Needs approval") : tr("진행 중", "In progress"))
                        .font(.callout.weight(.medium)).foregroundStyle(Color.brand)
                }
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 17)).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain).foregroundStyle(Color.quiet)
                .accessibilityLabel(tr("비서 연결", "Connections")).help(tr("비서 연결", "Connections"))
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach([Assistant.dots, .muse, .duet]) { agent in
                    AssistantView(state: state, agent: agent)
                }
            }
            .overlay(alignment: .top) {
                if let job = state.current, job.feed?.assistant == .muse ||
                    (job.delegation?.from == .dots && job.assistant == .muse) {
                    TransferLights(towardLead: job.assistant == .dots)
                        .offset(x: -87, y: 60)
                }
            }
            .padding(.top, 18).padding(.bottom, 24)
            if let row = state.current, !row.assistant.personal {
                HStack(spacing: 10) {
                    Image(systemName: row.assistant.symbol).foregroundStyle(Color.brand)
                    Text(row.assistant.id).fontWeight(.semibold).fixedSize()
                    Text(row.shortTask).lineLimit(1)
                    Spacer()
                    Text(row.stage == .requested ? tr("준비 중", "Preparing") : row.stage.label)
                        .foregroundStyle(Color.brand).fixedSize()
                    if state.canStop {
                        Button(tr("중지", "Stop")) { state.control() }.controlSize(.small)
                    }
                }
                .padding(12).background(Color.messageFill, in: RoundedRectangle(cornerRadius: 12))
                .padding(.bottom, 16)
                .transition(.opacity)
            }
            if let permission = state.permission {
                VStack(alignment: .leading, spacing: 9) {
                    Text(tr("도구 사용 요청", "Tool request")).font(.headline)
                    ScrollView {
                        Text([permission.action, permission.reason].compactMap { $0 }.joined(separator: "\n"))
                            .font(.body.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 72)
                    HStack {
                        Spacer()
                        Button(tr("거절", "Decline")) { state.control(approve: false) }
                        Button(tr("한 번 허용", "Allow once")) { state.control(approve: true) }
                    }
                }.padding(.bottom, 14)
            }
            Divider()
            HStack {
                Text(tr("최근 전달", "Recent handoffs")).font(.headline)
                Spacer()
                if !state.waiting.isEmpty {
                    Text(tr("대기 \(state.waiting.count)건", "\(state.waiting.count) queued")).foregroundStyle(Color.quiet)
                }
            }.padding(.top, 18).padding(.bottom, 6)
            VStack(spacing: 0) {
                if state.recent.isEmpty {
                    Text(tr("아직 전달한 작업이 없어요.", "No handoffs yet."))
                        .frame(maxWidth: .infinity, minHeight: 64).foregroundStyle(Color.quiet)
                }
                ForEach(state.recent) { row in
                    HStack(spacing: 9) {
                        Image(systemName: row.stage.symbol).frame(width: 17).foregroundStyle(row.stage.tint)
                        Text(row.feed?.title ?? row.shortTask).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(route(row))
                            .lineLimit(1).foregroundStyle(Color.quiet)
                        Text(row.stage == .finished && row.feed != nil ? tr("전달 완료", "Delivered") : row.stage.label)
                            .foregroundStyle(row.stage.tint).fixedSize()
                        Text(row.updated.formatted(date: Calendar.current.isDateInToday(row.updated) ? .omitted : .abbreviated, time: .shortened))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.quiet).fixedSize()
                    }
                    .frame(height: 34)
                    .transition(.opacity)
                }
            }.frame(height: 102, alignment: .top)
        }
        .animation(reduced ? nil : .easeOut(duration: 0.22), value: state.current?.id)
        .animation(reduced ? nil : .easeOut(duration: 0.2), value: state.recent.map(\.id))
        .padding(.horizontal, 26).padding(.top, 18).padding(.bottom, 21).frame(width: 568)
        .background(Color.surface.ignoresSafeArea()).tint(.brand)
        .sheet(isPresented: $settings) { Connections(state: state).tint(.brand) }
        .alert(tr("확인 필요", "Needs attention"),
               isPresented: Binding(get: { state.notice != nil }, set: { if !$0 { state.notice = nil } })) {
            Button(tr("확인", "OK")) { state.notice = nil }
        } message: { Text(state.notice ?? "") }
    }
}

private extension Job {
    var shortTask: String {
        if let feed { return feed.title }
        let first = request?.split(whereSeparator: \.isNewline).first
        return first.map { String($0.prefix(80)) } ?? tr("위임 작업", "Handoff")
    }
}

// Activity follows the actual sender. No timer advances work or fabricates completion.
private struct TransferLights: View {
    let towardLead: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let moving = !reduced && phase != .background
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { time in
            HStack(spacing: 5) {
                ForEach(0..<3) { index in
                    let step = towardLead ? 2 - index : index
                    let tick = time.date.timeIntervalSinceReferenceDate - Double(step) * 0.16
                    let light = moving ? max(0, cos(tick * 5)) : 0.5
                    Circle().fill(Color.brand).frame(width: 5, height: 5)
                        .scaleEffect(0.8 + 0.45 * light).opacity(0.25 + 0.75 * light)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct AssistantView: View {
    let state: Dashboard
    let agent: Assistant
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    private var activity: (task: String, label: String, busy: Bool, alert: Bool) {
        let center = state.briefings
        if let job = state.current {
            if job.assistant == agent {
                let label = job.feed != nil ? tr("받는 중", "Receiving") :
                    job.stage == .requested ? tr("준비 중", "Preparing") : tr("작업 중", "Working")
                return (job.shortTask, label, true, false)
            }
            if job.feed?.assistant == agent {
                return (job.shortTask, tr("전달 중", "Forwarding"), true, false)
            }
            if job.delegation?.from == agent {
                let worker = state.name(job.assistant)
                return (tr(worker + "에게 위임", "Assigned to " + worker), tr("답변 대기", "Awaiting reply"), false, false)
            }
        }
        if let feed = center.reading, feed.assistant == agent {
            return (feed.title, tr("확인 중", "Checking"), true, false)
        }
        if let job = state.waiting.last(where: { $0.assistant == agent }) {
            return (job.shortTask, tr("순서 대기", "Queued"), false, false)
        }
        let task: String = switch agent {
        case .dots: tr("메인 비서", "Lead assistant")
        case .muse: tr("인스타·스레드", "Instagram · Threads")
        default: tr("Gmail 요약", "Gmail reports")
        }
        if agent == .duet {
            if let problem = center.mailProblem(in: state) { return (task, problem, false, true) }
            if center.settings.mail?.enabled != true { return (task, tr("연결 안 됨", "Not linked"), false, false) }
        } else {
            if WebDestination(agent, identity: state.identity(agent))?.profile == nil || LocalTool.egoBrowser == nil {
                return (task, tr("연결 필요", "Link required"), false, true)
            }
            if center.issues.contains(where: { $0.assistant == agent }) ||
                Feed.webSources.contains(where: {
                    $0.assistant == agent && center.settings.feeds[$0.id] != nil && !center.matches($0, in: state)
                }) {
                return (task, tr("연결 확인", "Check link"), false, true)
            }
        }
        return (task, tr("대기 중", "Idle"), false, false)
    }

    var body: some View {
        let info = activity
        VStack(spacing: 0) {
            portrait(busy: info.busy)
            Text(state.name(agent)).font(.system(size: 17, weight: .semibold)).lineLimit(1).padding(.top, 12)
            Text(info.task).font(.callout).foregroundStyle(Color.quiet).lineLimit(1).padding(.top, 4)
            HStack(spacing: 5) {
                if info.alert {
                    Image(systemName: "exclamationmark.circle")
                } else {
                    Circle().frame(width: 6, height: 6)
                }
                Text(info.label)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(info.alert ? Color.warning : info.busy ? Color.brand : Color.quiet)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(info.busy || info.alert ? Color.messageFill : Color.panel, in: Capsule())
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
        .animation(reduced ? nil : .easeOut(duration: 0.2), value: info.label)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func portrait(busy: Bool) -> some View {
        let motion = state.motions[agent]
        let avatar = state.identity(agent).avatar.flatMap(NSImage.init(data:))
        let duet = agent == .duet ? DuetApp.installed().map { NSWorkspace.shared.icon(forFile: $0.url.path) } : nil
        let moving = busy && !reduced && phase != .background
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { time in
            let angle = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) * 240
            ZStack {
                if let duet, avatar == nil {
                    Image(nsImage: duet).resizable().scaledToFit().frame(width: 128, height: 128)
                } else if let picture = (moving ? motion?.image(.working, at: time.date) : nil) ?? avatar {
                    Circle().fill(Color.messageFill)
                    Image(nsImage: picture).resizable().scaledToFill()
                        .frame(width: 112, height: 112).clipShape(Circle())
                    Circle().strokeBorder(Color.line, lineWidth: 0.6)
                } else {
                    Image(systemName: agent.symbol).font(.system(size: 40)).foregroundStyle(Color.brand)
                }
                if busy {
                    Circle().trim(from: 0, to: moving ? 0.32 : 1)
                        .stroke(Color.brand, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(moving ? angle : 0)).padding(-5)
                }
            }
            .frame(width: 112, height: 112)
        }
        .frame(width: 128, height: 128)
        .accessibilityHidden(true)
    }
}
