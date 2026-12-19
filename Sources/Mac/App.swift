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

struct DashboardApp: App {
    @State private var dashboard = Dashboard()

    var body: some Scene {
        Window("Moa", id: "dashboard") {
            RootView(state: dashboard)
                .tint(.brand)
                .frame(minWidth: 975, minHeight: 610)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1230, height: 780)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(tr("계정 및 구독…", "Accounts & subscriptions…")) { dashboard.accounts.showing = true }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(!dashboard.canCompose || dashboard.checking)
            }
            CommandGroup(replacing: .newItem) {
                Button(tr("새 대화", "New chat")) { dashboard.compose() }
                    .keyboardShortcut("n")
                    .disabled(!dashboard.canStartChat)
                Button(tr("프로젝트 추가", "Add projects")) { dashboard.chooseFolder() }
                    .keyboardShortcut("o").disabled(!dashboard.canChange || dashboard.managing)
                Button(tr("새로고침", "Refresh")) { Task { await dashboard.refresh() } }
                    .keyboardShortcut("r").disabled(dashboard.checking || !dashboard.storageReady)
            }
        }
    }
}

struct RootView: View {
    @Bindable var state: Dashboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        @Bindable var center = state.briefings
        @Bindable var accounts = state.accounts
        let animate = state.isWorking && !reduceMotion
        WorkspaceView(state: state)
        .task(id: animate) {
            if animate { await state.activityIcon.animate() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await state.syncProfiles(returning: true) }
        }
        .onChange(of: state.benchmarks.models) { _, _ in
            Task { await state.benchmarks.refresh() }
        }
        .background(Color.surface)
        .sheet(isPresented: $state.composing) { Composer(state: state) }
        .sheet(isPresented: $accounts.showing) { AccountsView(state: state) }
        .sheet(isPresented: $state.managing) { ProjectSettings(state: state) }
        .sheet(isPresented: $center.showing) { BriefingPanel(state: state) }
        .environment(\.avatarMotions, state.motions)
        .alert(tr("확인 필요", "Needs attention"),
               isPresented: Binding(get: { state.notice != nil }, set: { if !$0 { state.notice = nil } })) {
            Button(tr("확인", "OK")) { state.notice = nil }
        } message: { Text(state.notice ?? "") }
        .task {
            let work = Bundle.main.bundleURL.deletingLastPathComponent()
            guard work.lastPathComponent == "work", work.deletingLastPathComponent().lastPathComponent == ".codex" else {
                state.notice = tr("빌드한 프로젝트 폴더에서 실행해 주세요.", "Run the app from the build folder.")
                return
            }
            // Launch Services can still return the previous icon after an in-place rebuild.
            if let file = Bundle.main.url(forResource: "Moa", withExtension: "icns"),
               let icon = NSImage(contentsOf: file) {
                NSApp.applicationIconImage = icon
            }
            await state.openStorage(at: work.appendingPathComponent("DashboardData"))
            await state.refresh()
            Task { await state.benchmarks.refresh() }
            var nextCheck = Date()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                await state.scan()
                Task { await state.runApprovedRelay() }
                if Date() >= nextCheck && state.canCompose && !state.briefings.running {
                    nextCheck = Date().addingTimeInterval(900)
                    Task { await state.benchmarks.refresh() }
                    Task {
                        await state.briefings.poll(in: state)
                        await state.syncProfiles()
                    }
                } else if state.briefings.settings.mail?.issue == .permission && DuetMailbox.hasAccess &&
                            !state.briefings.running && state.canCompose {
                    Task { await state.briefings.poll(in: state, mailOnly: true) }
                } else if state.syncing.isEmpty && !state.briefings.running {
                    await state.syncProfiles()
                }
            }
        }
    }
}

private struct AvatarMotionsKey: EnvironmentKey {
    static let defaultValue: [Assistant: ProfileMotion] = [:]
}

extension EnvironmentValues {
    var avatarMotions: [Assistant: ProfileMotion] {
        get { self[AvatarMotionsKey.self] }
        set { self[AvatarMotionsKey.self] = newValue }
    }
}

struct Avatar: View {
    let assistant: Assistant
    var picture: Data?
    var pose: AvatarPose = .idle
    var animate = true
    @Environment(\.avatarMotions) private var motions
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var hovering = false

    var body: some View {
        if let motion = motions[assistant], animate, !reduced {
            TimelineView(.animation(minimumInterval: 1 / 15, paused: phase != .active)) { time in
                if let image = motion.image(hovering && pose == .idle ? .waving : pose, at: time.date) {
                    Image(nsImage: image).resizable().scaledToFit()
                }
            }
            .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(assistant.id).onHover { hovering = $0 }
        } else if let picture, let image = NSImage(data: picture) {
            Image(nsImage: image).resizable().scaledToFill().frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityLabel(assistant.id)
        } else {
            Image(systemName: assistant.symbol).font(.system(size: 16, weight: .semibold))
                .frame(width: 36, height: 36).foregroundStyle(.primary)
                .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(assistant.id)
        }
    }
}

struct Status: View {
    let stage: Stage
    var body: some View {
        Label(stage.label, systemImage: stage.symbol).foregroundStyle(stage.tint)
            .font(.system(size: 12, weight: .medium)).fixedSize()
    }
}
