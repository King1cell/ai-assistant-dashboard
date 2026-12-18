import SwiftUI

struct ProjectList: View {
    let state: Dashboard

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(tr("프로젝트", "Projects"))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                Spacer()
                Button { state.chooseFolder() } label: {
                    Image(systemName: "plus").frame(width: 24, height: 24)
                }.buttonStyle(.plain)
                    .disabled(!state.canChange)
                    .help(tr("프로젝트 추가", "Add projects"))
                    .accessibilityLabel(tr("프로젝트 추가", "Add projects"))
            }.padding(.leading, 10).padding(.trailing, 4)
            if let general = state.general {
                row(general, icon: "tray")
            }
            ForEach(state.availableProjects) { project in
                row(project.path, icon: "folder")
            }
            if !state.sample && state.availableProjects.isEmpty {
                Button { state.chooseFolder() } label: {
                    Label(tr("폴더 추가", "Add folders"), systemImage: "folder.badge.plus")
                        .foregroundStyle(Color.brand).padding(.horizontal, 10).frame(height: 30)
                }.buttonStyle(.plain).disabled(!state.canChange)
            }
        }
    }

    func row(_ path: String, icon: String) -> some View {
        let selected = state.workspace.folder == path && state.screen != .usage
        let active = state.activeProject == path
        let issue = state.historyErrors.contains(path)
        let count = state.records.filter { $0.project == path }.count
        return Button { state.chooseProject(path) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18)
                    .foregroundStyle(selected ? Color.brand : Color.quiet)
                    .accessibilityHidden(true)
                Text(state.projectLabel(path)).fontWeight(selected ? .semibold : .regular)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
                if issue {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.warning)
                        .accessibilityLabel(tr("기록 확인 불가", "History unavailable"))
                } else if active {
                    ProgressView().controlSize(.small)
                } else if count > 0 {
                    Text("\(count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.quiet)
                }
            }
            .frame(height: 32).padding(.horizontal, 10).contentShape(Rectangle())
            .background(selected ? Color.brand.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain).help(path).disabled(state.sample)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ProjectSettings: View {
    let state: Dashboard
    @State private var erase: Project?
    @State private var remove: Project?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(tr("프로젝트 관리", "Manage projects")).font(.title2.bold())
                Spacer()
                Button { state.chooseFolder() } label: {
                    Label(tr("폴더 추가", "Add folders"), systemImage: "plus")
                }.disabled(!state.canChange)
            }
            Text(tr("Claude Code 관찰을 끄면 새 기록을 읽지 않아요. 외부 기록은 30일간 보관해요.",
                    "Turn off Claude Code observation to stop reading new activity. History expires in 30 days."))
                .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let general = state.general {
                        Label(tr("일반", "General"), systemImage: "tray").font(.headline)
                        Text(general).textSelection(.enabled).foregroundStyle(Color.quiet)
                    }
                    ForEach(state.availableProjects) { project in
                        Divider()
                        HStack {
                            Label(state.projectLabel(project.path), systemImage: "folder").font(.headline)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Toggle(tr("Claude Code 관찰", "Observe Claude Code"),
                                   isOn: Binding(get: { project.observing },
                                                 set: { state.observe($0, path: project.path) }))
                                .toggleStyle(.switch).controlSize(.small)
                                .accessibilityLabel(state.projectLabel(project.path) + " · " + tr("Claude Code 관찰", "Observe Claude Code"))
                        }
                        Text(project.path).textSelection(.enabled).foregroundStyle(Color.quiet)
                        HStack {
                            Button(tr("외부 기록 지우기", "Clear history")) { erase = project }
                                .accessibilityLabel(state.projectLabel(project.path) + " · " + tr("외부 기록 지우기", "Clear history"))
                            Spacer()
                            Button(tr("연결 해제", "Disconnect")) { remove = project }
                                .accessibilityLabel(state.projectLabel(project.path) + " · " + tr("연결 해제", "Disconnect"))
                                .disabled(state.activeProject == project.path)
                        }.controlSize(.small)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }.frame(height: 295)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
            InfoLine("Codex", state.inspection?.model ?? tr("실행 전 확인", "Check before sending"))
            InfoLine("Gemini", LocalTool.antigravity == nil ? tr("연결 안 됨", "Not connected") :
                     tr("Antigravity · 한도 조회", "Antigravity · Quota only"))
            InfoLine("Muse · Duet · Dots", tr("직접 전달", "Manual handoff"))
            HStack {
                if !state.workspace.includes(state.example.path) && FileManager.default.isReadableFile(atPath: state.example.path) {
                    Button(tr("예시 프로젝트", "Sample project")) { state.connect([state.example]) }
                }
                Spacer()
                Button(tr("닫기", "Done")) { state.managing = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width: 550)
        .alert(tr("이 폴더의 외부 기록을 지울까요?", "Clear this folder’s history?"),
               isPresented: .init(get: { erase != nil }, set: { if !$0 { erase = nil } }), presenting: erase) { project in
            Button(tr("취소", "Cancel"), role: .cancel) {}
            Button(tr("지우기", "Clear"), role: .destructive) {
                state.observe(project.observing, path: project.path, erase: true)
            }
        } message: { item in
            Text(item.name + "\n" + tr("원래 세션과 앱에서 맡긴 일은 남아요.", "Original sessions and dashboard tasks are kept."))
        }
        .alert(tr("프로젝트를 연결 해제할까요?", "Disconnect project?"),
               isPresented: .init(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { item in
            Button(tr("취소", "Cancel"), role: .cancel) {}
            Button(tr("연결 해제", "Disconnect"), role: .destructive) { state.disconnect(item.path) }
        } message: { item in
            Text(item.name + "\n" + tr("초안은 사라져요. 폴더와 저장된 작업은 남고 관찰은 중단돼요.",
                                      "The draft will be discarded. Files and saved tasks remain. Observation stops."))
        }
    }
}
