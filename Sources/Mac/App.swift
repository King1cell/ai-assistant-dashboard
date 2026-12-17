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
        .defaultSize(width: 1160, height: 736)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(tr("새 작업", "New task")) { dashboard.compose() }
                    .keyboardShortcut("n")
                    .disabled(dashboard.workspace.folder == nil || dashboard.active != nil || dashboard.composing)
                Button(tr("새로고침", "Refresh")) { Task { await dashboard.refresh() } }
                    .keyboardShortcut("r").disabled(dashboard.checking || dashboard.workspace.folder == nil)
            }
        }
    }
}

struct RootView: View {
    @Bindable var state: Dashboard
    var body: some View {
        Group {
            if state.workspace.folder == nil { Welcome(state: state) }
            else { WorkspaceView(state: state) }
        }
        .background(Color.surface)
        .sheet(isPresented: $state.composing) { Composer(state: state) }
        .sheet(isPresented: $state.managing) { ProjectSettings(state: state) }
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
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                await state.scan()
            }
        }
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white).frame(width: 32, height: 32)
                .background(LinearGradient(colors: [Color(red: 0.08, green: 0.59, blue: 0.49),
                                                   Color(red: 0, green: 0.33, blue: 0.32)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            Text(tr("AI 비서", "AI Assistants")).font(.system(size: 17, weight: .bold))
        }
    }
}

struct Welcome: View {
    let state: Dashboard
    @State private var tour = false
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 22) {
                Brand()
                Spacer()
                Text(tr("프로젝트 연결", "Connect a project")).font(.system(size: 30, weight: .bold))
                Text(tr("폴더를 고르면 기존 Claude Code 작업과\n새로 맡긴 일을 함께 볼 수 있어요.",
                        "Pick a folder to see Claude Code activity\nalongside tasks you assign here."))
                    .foregroundStyle(Color.quiet).font(.system(size: 15)).lineSpacing(5)
                HStack(spacing: 12) {
                    Button { state.chooseFolder() } label: {
                        Label(tr("폴더 선택", "Choose folder"), systemImage: "folder")
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!state.storageReady)
                    if state.storageReady {
                        Button(tr("예시 프로젝트", "Sample project")) { state.connect(state.example) }
                    }
                    Button(tr("둘러보기", "Preview")) { tour = true }
                }.controlSize(.large)
                    .sheet(isPresented: $tour) { Tour() }
                if !state.storageReady {
                    Label(tr("외장 디스크 접근을 허용해 주세요.", "Allow access to the project volume."), systemImage: "externaldrive")
                }
                Spacer()
                Label(tr("외부 대화는 저장하지 않아요.", "External chats stay private."), systemImage: "lock")
                    .foregroundStyle(Color.quiet)
            }.padding(.horizontal, 60).padding(.vertical, 50).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 22) {
                Text(tr("미리보기", "Preview")).font(.headline).foregroundStyle(Color.quiet)
                VStack(spacing: 0) {
                    preview(.claude, tr("코드 검토", "Code review"), tr("터미널에서 시작", "From Terminal"), .running)
                    Divider().padding(.leading, 68)
                    preview(.codex, tr("회의록 정리", "Meeting notes"), tr("앱에서 시작", "From dashboard"), .finished)
                    Divider().padding(.leading, 68)
                    preview(.muse, tr("자료 조사", "Research"), tr("직접 전달", "Manual handoff"), .prepared)
                }
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.08), radius: 26, y: 12)
                .frame(maxWidth: 410)
            }
            .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [Color.brand.opacity(0.12), Color.brand.opacity(0.025)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    func preview(_ assistant: Assistant, _ title: String, _ source: String, _ stage: Stage) -> some View {
        HStack(spacing: 12) {
            Avatar(assistant: assistant)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(assistant.id + " · " + source).font(.system(size: 12)).foregroundStyle(Color.quiet)
            }
            Spacer()
            Status(stage: stage)
        }.padding(20)
    }
}

struct Avatar: View {
    let assistant: Assistant
    var body: some View {
        Image(systemName: assistant.symbol).font(.system(size: 16, weight: .semibold))
            .frame(width: 36, height: 36).foregroundStyle(assistant.tint)
            .background(assistant.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(assistant.id)
    }
}

struct Status: View {
    let stage: Stage
    var body: some View {
        Label(stage.label, systemImage: stage.symbol).foregroundStyle(stage.tint)
            .font(.system(size: 12, weight: .medium)).fixedSize()
    }
}
