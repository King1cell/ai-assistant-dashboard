import SwiftUI

struct Composer: View {
    @Bindable var state: Dashboard
    @FocusState private var writing: Bool
    @State private var preview = false
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(tr("새 작업", "New task")).font(.title2.bold())
                Spacer()
                Picker(tr("프로젝트", "Project"), selection: Binding(
                    get: { state.draftPath ?? "" }, set: { state.chooseDraft($0) }
                )) {
                    ForEach(state.workspace.projects) { project in
                        Text(state.projectLabel(project.path)).tag(project.path)
                    }
                }.frame(maxWidth: 285).disabled(state.checking || state.reviewing != nil)
            }
            if let path = state.draftPath {
                Text(path).font(.system(size: 12)).foregroundStyle(Color.quiet)
                    .lineLimit(1).truncationMode(.middle).help(path)
            }
            HStack {
                Picker(tr("담당", "Assistant"), selection: $state.draft.assistant) {
                    ForEach(Assistant.allCases) { agent in
                        Text(state.name(agent)).tag(agent)
                    }
                }.disabled(state.checking || state.reviewing != nil)
                if let from = state.reviewing?.delegation?.from {
                    Text(from.id + tr("에서 위임", " handoff")).foregroundStyle(Color.quiet)
                } else if state.draft.valid, let agent = state.recommendation {
                    Button(tr("추천 · ", "Suggested · ") + agent.id) { state.draft.assistant = agent }
                        .disabled(state.checking)
                        .help(tr("조사엔 Gemini, 문서 검토엔 Claude, 구현엔 Codex를 먼저 추천해요.",
                                 "Prefer Gemini for research, Claude for writing and Codex for coding."))
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $state.draft.request).disabled(state.reviewing != nil).focused($writing).scrollContentBackground(.hidden)
                        .accessibilityLabel(tr("요청", "Request"))
                    if state.draft.request.isEmpty {
                        Text(tr("어떤 일을 맡길까요?", "What needs doing?")).foregroundStyle(.secondary)
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }.font(.system(size: 15)).frame(height: 98).padding(12)
                HStack {
                    if state.reviewing != nil {
                        Label(tr("승인한 내용만 전달", "Exact request only"), systemImage: "lock")
                    } else if let file = state.draft.attachment {
                        Label(file.name, systemImage: "doc.text").lineLimit(1)
                        Button { state.draft.attachment = nil } label: { Image(systemName: "xmark.circle") }
                            .accessibilityLabel(tr("첨부 삭제", "Remove attachment"))
                    } else {
                        if state.draftPath != state.general {
                            Button { state.attach() } label: { Label(tr("문서 첨부", "Attach file"), systemImage: "paperclip") }
                        } else {
                            Text(tr("문서를 첨부하려면 폴더를 선택하세요.", "Select a project to attach a file."))
                                .foregroundStyle(Color.quiet).font(.callout)
                        }
                        if state.draftPath == state.example.path {
                            Button(tr("예시 회의록", "Sample notes")) { state.attach(example: true) }
                        }
                    }
                    Spacer()
                    Button(tr("미리보기", "Preview")) { preview = true }.disabled(!state.draft.valid)
                }.padding(12).buttonStyle(.borderless)
            }.background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(writing ? Color.brand : Color.line))
            if state.draft.assistant.manual {
                if !state.identity(state.draft.assistant).instructions.isEmpty {
                    Toggle(tr("이 비서의 지침 포함", "Include this assistant’s instructions"), isOn: $state.includeInstructions)
                }
                Label(tr("요청을 복사한 뒤 해당 앱에서 직접 보내세요.", "Copy the request and send it from the assistant’s app."),
                      systemImage: "doc.on.doc").foregroundStyle(Color.quiet)
            } else {
                HStack {
                    Text(state.draft.assistant == .gemini ? "Gemini · Antigravity" : state.draft.assistant.id).font(.headline)
                    Spacer()
                    if state.checking { ProgressView().controlSize(.small) }
                    if state.reviewed {
                        Button(tr("수정", "Edit")) { state.discardReview() }
                    }
                }
                if state.draft.assistant != .codex {
                    if let info = state.commandReview {
                        InfoLine(tr("실행 설정", "Settings"), [info.model, info.effort].filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                    Text(tr("기존 계정과 권한으로 실행해요. 추가 승인이 필요한 동작은 제한될 수 있어요.",
                            "Uses your account and permissions. Actions requiring approval may be limited."))
                        .foregroundStyle(Color.quiet)
                } else if let profile = state.inspection?.profile {
                    VStack(spacing: 10) {
                        InfoLine(tr("모델", "Model"), profile.model + " · " + profile.effort)
                        InfoLine(tr("권한", "Access"), profile.access + " · " + profile.approvals)
                        InfoLine(tr("남은 한도", "Remaining"), quota)
                    }
                    Text(tr("Codex는 기존 권한으로 선택한 폴더에 접근해요.",
                            "Existing Codex permissions apply to the selected folder."))
                        .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                } else if !state.checking {
                    InfoLine(tr("모델", "Model"), state.inspection?.model ?? tr("실행 전 확인", "Check before sending"))
                    InfoLine(tr("남은 한도", "Remaining"), quota)
                    Text(tr("실행 조건을 확인하면 Codex 세션 한 개가 열려요.",
                            "Review opens one Codex session.")).foregroundStyle(Color.quiet)
                }
            }
            if let error = state.draftError {
                Text(error).foregroundStyle(Color.warning)
            } else if state.draft.request.utf8.count > 32768 {
                Text(tr("요청은 32KB까지 쓸 수 있어요.", "Requests are limited to 32 KB.")).foregroundStyle(Color.warning)
            }
            Divider()
            HStack {
                if state.active != nil {
                    ProgressView().controlSize(.small)
                    Text(tr("설정 확인 중", "Checking settings"))
                } else {
                    Text(state.draft.assistant.manual ? tr("자동 전송 없음", "No automatic delivery")
                         : tr("1회 실행 · 재시도 없음", "1 run · No retries")).foregroundStyle(Color.quiet)
                }
                Spacer()
                Button(tr("닫기", "Close")) { state.composing = false }.keyboardShortcut(.cancelAction)
                if !state.draft.assistant.manual && !state.reviewed {
                    Button(tr("실행 조건 확인", "Review settings")) { Task { await state.review() } }
                        .buttonStyle(.borderedProminent).disabled(!state.draft.valid || state.checking)
                } else {
                    Button(state.draft.assistant.manual ? tr("요청 준비", "Prepare") : tr("맡기기", "Assign")) {
                        Task { await state.send() }
                    }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
                    .disabled(!state.canSubmit)
                }
            }.controlSize(.large)
        }
        .padding(25).frame(width: 585)
        .disabled(state.active != nil).interactiveDismissDisabled(state.active != nil)
        .onAppear { writing = true }
        .onDisappear { state.closeComposer() }
        .onChange(of: state.draft.assistant) { _, _ in state.discardReview() }
        .sheet(isPresented: $preview) {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("보낼 내용", "Message preview")).font(.headline)
                ScrollView { Text(state.deliveryText).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                Button(tr("닫기", "Close")) { preview = false }.keyboardShortcut(.cancelAction)
            }.padding(24).frame(width: 530, height: 420)
        }
    }

    var quota: String {
        guard let info = state.inspection else { return tr("실행 전 확인", "Check before sending") }
        guard !info.limits.isEmpty else { return tr("확인 불가", "Unknown") }
        return info.limits.map { $0.summary }.joined(separator: " · ")
    }
}

struct InfoLine: View {
    let name: String
    let value: String
    init(_ name: String, _ value: String) { self.name = name; self.value = value }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text(name).foregroundStyle(Color.quiet)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}
