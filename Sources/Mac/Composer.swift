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
                Label(state.projectName, systemImage: "folder").foregroundStyle(Color.quiet)
                    .lineLimit(1).truncationMode(.middle)
            }
            Picker(tr("담당", "Assistant"), selection: $state.draft.assistant) {
                ForEach(Assistant.allCases.filter { $0.manual || $0 == .codex }) { agent in
                    Text(agent.id).tag(agent)
                }
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $state.draft.request).focused($writing).scrollContentBackground(.hidden)
                        .accessibilityLabel(tr("요청", "Request"))
                    if state.draft.request.isEmpty {
                        Text(tr("어떤 일을 맡길까요?", "What needs doing?")).foregroundStyle(.secondary)
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }.font(.system(size: 15)).frame(height: 98).padding(12)
                HStack {
                    if let file = state.draft.attachment {
                        Label(file.name, systemImage: "doc.text").lineLimit(1)
                        Button { state.draft.attachment = nil } label: { Image(systemName: "xmark.circle") }
                            .accessibilityLabel(tr("첨부 삭제", "Remove attachment"))
                    } else {
                        Button { state.attach() } label: { Label(tr("문서 첨부", "Attach file"), systemImage: "paperclip") }
                        if state.workspace.folder == state.example.path {
                            Button(tr("예시 회의록", "Sample notes")) { state.attach(example: true) }
                        }
                    }
                    Spacer()
                    Button(tr("미리보기", "Preview")) { preview = true }.disabled(!state.draft.valid)
                }.padding(12).buttonStyle(.borderless)
            }.background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(writing ? Color.brand : Color.line))
            if state.draft.assistant.manual {
                Label(tr("요청을 복사한 뒤 해당 앱에서 직접 보내세요.", "Copy the request and send it from the assistant’s app."),
                      systemImage: "doc.on.doc").foregroundStyle(Color.quiet)
            } else {
                HStack {
                    Text(tr("Codex 설정", "Codex settings")).font(.headline)
                    Spacer()
                    if state.checking { ProgressView().controlSize(.small) }
                    if state.inspection?.profile != nil {
                        Button(tr("수정", "Edit")) { state.discardReview() }
                    }
                }
                if let profile = state.inspection?.profile {
                    VStack(spacing: 10) {
                        InfoLine(tr("모델", "Model"), profile.model + " · " + profile.effort)
                        InfoLine(tr("권한", "Access"), profile.access + " · " + profile.approvals)
                        InfoLine(tr("남은 한도", "Remaining"), quota)
                    }
                    Text(tr("첨부한 내용이 요청에 포함돼요. Codex는 기존 권한으로 이 폴더에 접근할 수 있어요.",
                            "The attachment is included. Existing Codex permissions apply to this folder."))
                        .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                } else if !state.checking {
                    InfoLine(tr("모델", "Model"), state.inspection?.model ?? tr("확인 필요", "Check settings"))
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
                if !state.draft.assistant.manual && state.inspection?.profile == nil {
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
        .onDisappear { state.discardReview() }
        .onChange(of: state.draft.assistant) { _, _ in state.discardReview() }
        .sheet(isPresented: $preview) {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("보낼 내용", "Message preview")).font(.headline)
                ScrollView { Text(state.draft.payload).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                Button(tr("닫기", "Close")) { preview = false }.keyboardShortcut(.cancelAction)
            }.padding(24).frame(width: 530, height: 420)
        }
    }

    var quota: String {
        guard let info = state.inspection, !info.limits.isEmpty else { return tr("확인 불가", "Unknown") }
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

struct ProjectSettings: View {
    let state: Dashboard
    @State private var confirm = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("연결 관리", "Connections")).font(.title2.bold())
            HStack {
                Label(state.projectName, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(tr("폴더 변경", "Change folder")) { state.chooseFolder() }.disabled(!state.canChange)
            }
            Text(state.workspace.folder ?? "").textSelection(.enabled).foregroundStyle(Color.quiet)
            Toggle(tr("Claude Code 작업 관찰", "Observe Claude Code sessions"),
                   isOn: Binding(get: { state.workspace.observing }, set: { state.observe($0) }))
            Text(tr("이 폴더의 상태·시각·모델·사용량만 30일간 보관해요. 관찰을 끄면 새 기록을 읽지 않아요.",
                    "Keep session metadata for 30 days. Turn observation off to stop reading new activity."))
                .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            Button(tr("외부 기록 지우기", "Clear external history"), role: .destructive) { confirm = true }
            Divider()
            InfoLine("Codex", state.inspection?.model ?? tr("설정 확인 필요", "Check settings"))
            InfoLine("Gemini", LocalTool.antigravity == nil ? tr("연결 안 됨", "Not connected") :
                     tr("Antigravity · 한도 조회", "Antigravity · Quota only"))
            InfoLine("Muse · Duet · Dots", tr("직접 전달", "Manual handoff"))
            HStack { Spacer(); Button(tr("닫기", "Done")) { state.managing = false }.keyboardShortcut(.defaultAction) }
        }.padding(26).frame(width: 480)
        .alert(tr("모든 폴더의 외부 기록을 지울까요?", "Clear external history for all folders?"), isPresented: $confirm) {
            Button(tr("취소", "Cancel"), role: .cancel) {}
            Button(tr("지우기", "Clear"), role: .destructive) { state.observe(state.workspace.observing, erase: true) }
        } message: {
            Text(tr("원래 세션과 앱에서 맡긴 일은 남아요.", "Original sessions and dashboard tasks are kept."))
        }
    }
}
