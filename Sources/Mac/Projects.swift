import SwiftUI

struct ProjectList: View {
    let state: Dashboard
    @State private var collapsed: Set<String> = []

    private var paths: [String] {
        [state.general].compactMap { $0 } + state.availableProjects.map(\.path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("프로젝트", "Projects")).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
                Spacer()
                Button { state.chooseFolder() } label: {
                    Image(systemName: "folder.badge.plus").frame(width: 24, height: 24)
                }.buttonStyle(.plain).disabled(!state.canChange)
                    .help(tr("프로젝트 추가", "Add projects")).accessibilityLabel(tr("프로젝트 추가", "Add projects"))
            }.padding(.leading, 10).padding(.trailing, 4)
            let projects = paths.map { ($0, results($0)) }.filter { state.chatSearch.isEmpty || !$0.1.isEmpty }
            if projects.isEmpty && !state.chatSearch.isEmpty {
                Text(tr("검색 결과 없음", "No matches")).foregroundStyle(Color.quiet).padding(10)
            }
            ForEach(projects, id: \.0) { path, chats in
                folder(path, chats: chats)
            }
        }
        .onChange(of: state.focusRequest) { _, _ in
            if let path = state.draftPath { collapsed.remove(path) }
        }
    }

    private func results(_ path: String) -> [Conversation] {
        let query = state.chatSearch
        let items = state.conversations(path)
        if query.isEmpty || state.projectLabel(path).localizedCaseInsensitiveContains(query) { return items }
        return items.filter { chat in
            chat.title.localizedCaseInsensitiveContains(query) || chat.turns.contains { job in
                [job.request, job.result, state.name(job.assistant), job.attachment].compactMap { $0 }
                    .contains { $0.localizedCaseInsensitiveContains(query) }
            }
        }
    }

    private func folder(_ path: String, chats: [Conversation]) -> some View {
        let current = state.screen == .chat && state.draftPath == path
        let expanded = !collapsed.contains(path) || !state.chatSearch.isEmpty
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Button {
                    if expanded { collapsed.insert(path) } else { collapsed.remove(path) }
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.quiet)
                        .frame(width: 14, height: 26).contentShape(Rectangle())
                }.disabled(chats.isEmpty || !state.chatSearch.isEmpty)
                    .accessibilityLabel(expanded ? tr("접기", "Collapse") : tr("펼치기", "Expand"))
                Button { state.openChat(path) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: path == state.general ? "tray" : "folder")
                            .foregroundStyle(current ? Color.brand : Color.quiet)
                        Text(state.projectLabel(path)).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if state.historyErrors.contains(path) {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.warning)
                                .accessibilityLabel(tr("기록 확인 불가", "History unavailable"))
                        }
                    }.frame(height: 30).contentShape(Rectangle())
                }.help(path)
                Button { state.compose(in: path) } label: {
                    Image(systemName: "plus").foregroundStyle(Color.quiet).frame(width: 22, height: 26)
                        .contentShape(Rectangle())
                }.help(tr("새 대화", "New chat")).disabled(!state.canStartChat)
                    .accessibilityLabel(state.projectLabel(path) + " · " + tr("새 대화", "New chat"))
            }.padding(.horizontal, 5)
                .background(current && (state.chat == nil || !expanded) ? Color.selectionFill : .clear,
                            in: RoundedRectangle(cornerRadius: 8))
            if expanded {
                ForEach(chats) { chat in
                    let selected = current && state.chatID == chat.id
                    let stage = chat.progress.stage
                    Button { state.openChat(path, id: chat.id) } label: {
                        HStack(spacing: 7) {
                            Text(chat.title).lineLimit(1).truncationMode(.tail)
                                .fontWeight(selected ? .semibold : .regular)
                                .foregroundStyle(selected ? Color.brand : Color.primary)
                            Spacer(minLength: 0)
                            if stage.active || stage.needsAttention {
                                Image(systemName: stage.symbol).foregroundStyle(stage.tint).accessibilityLabel(stage.label)
                            } else {
                                let today = Calendar.current.isDateInToday(chat.last.started)
                                Text(chat.last.started, format: today ? .dateTime.hour(.twoDigits(amPM: .omitted)).minute() : .dateTime.month(.twoDigits).day(.twoDigits))
                                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.quiet)
                            }
                        }.padding(.leading, 28).padding(.trailing, 9).frame(height: 31).contentShape(Rectangle())
                            .background(selected ? Color.selectionFill : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }.help(chat.first.title).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }.buttonStyle(.plain)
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
                     tr("Antigravity", "Antigravity"))
            InfoLine("Muse · Dots", "Ego Lite")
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
