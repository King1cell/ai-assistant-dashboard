import SwiftUI

@main struct DashboardApp: App {
    @State private var dashboard: Dashboard
    init() {
        signal(SIGPIPE, SIG_IGN)
        let work = Bundle.main.bundleURL.deletingLastPathComponent()
        let base = work.deletingLastPathComponent()
        if work.lastPathComponent == "work", base.lastPathComponent == ".codex" {
            setenv("TMPDIR", base.appendingPathComponent("tmp").path, 1)
            setenv("XDG_CACHE_HOME", base.appendingPathComponent("cache").path, 1)
        }
        _dashboard = State(initialValue: Dashboard())
    }

    var body: some Scene {
        Window(tr("AI 비서", "AI Assistants"), id: "dashboard") {
            RootView(state: dashboard)
                .tint(.brand)
                .frame(minWidth: 975, minHeight: 610)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1230, height: 780)
        .commands {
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
    var body: some View {
        @Bindable var center = state.briefings
        WorkspaceView(state: state)
        .background(Color.surface)
        .sheet(isPresented: $state.composing) { Composer(state: state) }
        .sheet(isPresented: $state.managing) { ProjectSettings(state: state) }
        .sheet(isPresented: $center.showing) { BriefingPanel(state: state) }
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
            await state.openStorage(at: work.appendingPathComponent("DashboardData"))
            await state.refresh()
            var nextCheck = Date()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                await state.scan()
                if Date() >= nextCheck && state.canCompose && !state.briefings.running {
                    nextCheck = Date().addingTimeInterval(900)
                    Task { await state.briefings.poll(in: state) }
                }
            }
        }
    }
}

struct Avatar: View {
    let assistant: Assistant
    var picture: Data?
    var body: some View {
        if let picture, let image = NSImage(data: picture) {
            Image(nsImage: image).resizable().scaledToFill().frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityLabel(assistant.id)
        } else {
            Image(systemName: assistant.symbol).font(.system(size: 16, weight: .semibold))
            .frame(width: 36, height: 36).foregroundStyle(assistant.tint)
            .background(assistant.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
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
