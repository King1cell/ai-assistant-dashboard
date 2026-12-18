import SwiftUI

struct JobDetail: View {
    let state: Dashboard
    let job: Job
    @State private var deleting = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Avatar(assistant: job.assistant, picture: state.identity(job.assistant).avatar,
                       pose: job.stage.active ? .working : .idle)
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.name(job.assistant)).font(.headline)
                    Text(job.source + " · " + state.projectLabel(job.project))
                        .foregroundStyle(Color.quiet).font(.system(size: 12))
                        .lineLimit(1).truncationMode(.middle).help(job.project)
                }
                Spacer()
                if !job.external {
                    Button { state.showJob(job) } label: { Image(systemName: "bubble.left") }
                        .help(tr("대화 열기", "Open chat")).accessibilityLabel(tr("대화 열기", "Open chat"))
                }
                Status(stage: job.displayedStage)
                if !state.sample && !job.external && !job.resumable && job.stage != .requested && state.active != job.id {
                    Button { deleting = true } label: { Image(systemName: "trash").frame(width: 24, height: 24) }
                        .buttonStyle(.plain).foregroundStyle(Color.quiet).padding(.leading, 6)
                        .accessibilityLabel(tr("작업 삭제", "Delete task"))
                }
            }.padding(.horizontal, 28).padding(.vertical, 18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(job.title).font(.system(size: 22, weight: .semibold)).lineSpacing(4)
                            .lineLimit(3).textSelection(.enabled)
                        HStack(spacing: 12) {
                            Text(job.updated, format: .dateTime.year().month().day().hour().minute())
                            if let name = job.attachment { Label(name, systemImage: "paperclip").lineLimit(1) }
                        }.foregroundStyle(Color.quiet)
                    }
                    if job.external { history.disabled(state.sample) }
                    else {
                        if let request = job.request, request != job.title || request.count > 45 {
                            DisclosureGroup(tr("요청 전문", "Full request")) {
                                Text(request).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                            }
                        }
                        JobActions(state: state, job: job)
                        if let session = job.thread?.lowercased() {
                            let hooks = state.records.filter {
                                $0.auxiliary?.parent == session && $0.project == job.project && $0.auxiliary?.source == job.assistant
                            }
                            ForEach(hooks) { hook in
                                Button {
                                    state.navigate(.terminal)
                                    state.selected = hook.id
                                } label: {
                                    Label(tr("부가 호출 · 옵시디언 기록", "Auxiliary · Obsidian log"), systemImage: "arrow.triangle.branch")
                                }
                            }
                        }
                        if let answer = job.result {
                            VStack(alignment: .leading, spacing: 16) {
                                HStack {
                                    Text(tr("결과", "Result")).font(.system(size: 16, weight: .semibold))
                                    Spacer()
                                    CopyButton(answer, label: tr("복사", "Copy"))
                                }
                                Answer(text: answer).equatable()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(20).background(Color.brand.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        if job.assistant == .gemini {
                            InfoLine(tr("실행 도구", "Runner"), "Antigravity")
                            if job.model == nil, let profile = job.profile {
                                InfoLine(tr("선택 모델", "Selected model"), profile)
                                InfoLine(tr("응답 모델", "Response model"), tr("미보고", "Unreported"))
                            }
                        }
                        if let model = job.model { InfoLine(tr("모델", "Model"), model) }
                        if let tokens = job.usage {
                            Text(job.auxiliary != nil ? tr("부가 호출", "Auxiliary") : job.external ? tr("마지막 응답", "Latest reply") : tr("작업 사용량", "Task usage"))
                                .font(.headline)
                            InfoLine(tr("입력 · 출력", "Input · Output"),
                                     "\(tokens.input.formatted()) · \(tokens.output.formatted()) " + tr("토큰", "tokens"))
                            if let thinking = tokens.thinking {
                                InfoLine(tr("추론", "Thinking"), thinking.formatted())
                            }
                            if let written = tokens.cacheWrite {
                                InfoLine(tr("캐시 쓰기", "Cache write"), written.formatted())
                            }
                            if let cached = tokens.cached {
                                InfoLine(tr("캐시 읽기", "Cache read"), cached.formatted())
                            }
                        } else if let session = job.sessionUsage {
                            InfoLine(tr("세션 누적 입력 · 출력", "Session input · output"),
                                     "\(session.input.formatted()) · \(session.output.formatted())")
                            Text(tr("이전 누적값을 대조할 수 없어 이번 작업은 합계에서 제외했어요.",
                                    "No reliable baseline. This turn is excluded from the total."))
                                .foregroundStyle(Color.quiet)
                        } else if job.countsAsSubmission { InfoLine(tr("사용량", "Usage"), tr("확인 불가", "Unavailable")) }
                        DisclosureGroup(tr("실행 정보", "Run details")) {
                            VStack(spacing: 10) {
                                if let profile = job.profile { InfoLine(tr("설정", "Settings"), profile) }
                                InfoLine(tr("작업 번호", "Task ID"), job.id)
                                if let thread = job.thread { InfoLine(tr("세션", "Session"), thread) }
                                if let turn = job.turn { InfoLine(tr("실행", "Turn"), turn) }
                            }.padding(.top, 10).font(.system(size: 12))
                        }
                    }
                }.frame(maxWidth: 705, alignment: .leading).padding(30).frame(maxWidth: .infinity)
            }
        }
        .alert(tr("이 작업을 지울까요?", "Delete this task?"), isPresented: $deleting) {
            Button(tr("취소", "Cancel"), role: .cancel) {}
            Button(tr("삭제", "Delete"), role: .destructive) { state.remove(job) }
        } message: { Text(tr("앱에 저장한 요청과 결과가 삭제돼요.", "The local request and result will be removed.")) }
    }

    @ViewBuilder private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("읽기 전용", "Read only"), systemImage: "eye").font(.headline)
            Text(tr("원문과 결과는 Claude Code에서 확인하세요.", "Open Claude Code for the conversation and results."))
                .foregroundStyle(Color.quiet)
            if let session = job.thread, UUID(uuidString: session) != nil {
                CopyButton("claude --resume " + session, label: tr("재개 명령 복사", "Copy resume command"))
            }
            Button(tr("폴더 열기", "Open folder")) { NSWorkspace.shared.open(URL(fileURLWithPath: job.project)) }
        }
    }
}

struct JobActions: View {
    let state: Dashboard
    let job: Job
    @State private var result = ""

    var body: some View {
        if let step = job.step {
            let links = step.after.map(String.init).joined(separator: ", ")
            HStack {
                Label(tr("\(step.number)단계", "Step \(step.number)"), systemImage: "person.2")
                if !links.isEmpty {
                    Text(tr("· \(links)단계 답변 포함", "· With answers from \(links)"))
                }
            }.font(.callout).foregroundStyle(Color.quiet)
            if job.stage == .requested {
                let ready = job.proposalText(in: state.records) != nil
                if !ready {
                    Text(job.inputs(in: state.records) == nil ? tr("이전 답변 대기 중", "Waiting for earlier answers") :
                         tr("전달할 답변이 64KB를 넘어요.", "Linked answers exceed 64 KB.")).foregroundStyle(Color.quiet)
                }
                HStack {
                    Button(tr("거절", "Decline")) { state.decline(job) }
                    Button(tr("이 단계만 검토", "Review this step")) { state.reviewProposal(job) }.disabled(!ready)
                }.disabled(!state.canCompose || state.checking)
            }
        } else if let source = job.delegation, state.screen != .chat || job.stage == .requested {
            VStack(alignment: .leading, spacing: 10) {
                Label(source.from.id + " → " + job.assistant.id, systemImage: "arrow.triangle.branch")
                    .font(.headline)
                Text(tr("요청 묶음 · ", "Request group · ") + source.group.uuidString.prefix(8))
                    .foregroundStyle(Color.quiet)
                ForEach(state.records.filter { $0.id != job.id && $0.project == job.project && $0.delegation == source }) { sibling in
                    Button(sibling.assistant.id + " · " + sibling.stage.label) {
                        state.showJob(sibling)
                    }
                }
                if job.stage == .requested {
                    Text(tr("요청자가 표시한 출처예요. 폴더와 요청을 확인하세요.",
                            "The requester supplied the origin. Check the folder and message.")).foregroundStyle(Color.quiet)
                    HStack {
                        Button(tr("거절", "Decline")) { state.decline(job) }
                        Button(tr("요청 검토", "Review request")) { state.reviewProposal(job) }
                            .buttonStyle(.borderedProminent).disabled(!state.canCompose || state.checking)
                    }
                }
            }
        }
        let allowed = job.toolApprovals ?? 0
        let denied = job.toolDeclines ?? 0
        if allowed + denied > 0 {
            Text(tr("도구 · 이번만 허용 \(allowed) · 거절 \(denied)", "Tools · Allowed once \(allowed) · Declined \(denied)"))
                .font(.callout).foregroundStyle(Color.quiet)
            if denied > 0 && (job.step != nil || job.coordination != nil) && job.stage == .finished {
                Text(tr("이 답변은 자동 전달하지 않아요.", "Automatic sharing of this answer is on hold."))
                    .foregroundStyle(Color.warning)
            }
        }
        if [.prepared, .delivered].contains(job.stage) { handoff.disabled(state.sample) }
        if state.active == job.id { controls }
        if job.webDelivery == .blocked {
            Text(tr("전송 보류 · 로그인, 비서 주소와 기존 입력을 확인하세요.", "Not sent. Check sign-in, the chat link and unsent drafts."))
                .foregroundStyle(Color.warning)
            AssistantLink(identity: state.identity(job.assistant), assistant: job.assistant)
        } else if job.needsCommandReceipt || (job.stage == .uncertain && job.webDelivery == .unconfirmed) {
            AnswerLookup(state: state, job: job).id(job.id)
        } else if job.stage == .stopped && job.canContinue {
            Text(tr("같은 비서를 선택하고 ‘이어서’로 다음 메시지를 보낼 수 있어요.",
                    "Choose this assistant and Resume to send a follow-up.")).foregroundStyle(Color.quiet)
        } else if job.stage == .uncertain && job.assistant != .codex {
            Text(tr("접수 여부를 원래 앱에서 확인하세요. 다시 보내지 않았어요.",
                    "Check the original app for receipt. Nothing was resubmitted."))
        } else if job.stage == .uncertain || job.stage == .stopUnconfirmed {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("연결이 끊겼어요. 기존 요청만 다시 확인해요.",
                        "Connection lost. Check the original request without resending."))
                Button(tr("접수 확인", "Check receipt")) { Task { await state.refresh() } }
                    .disabled(state.checking)
            }
        } else if job.stage == .failed && denied > 0 {
            Text(tr("도구 거절 후 완료를 확인하지 못했어요. 다시 보내지 않았어요.",
                    "No confirmed completion after declining a tool. Nothing was resubmitted."))
                .foregroundStyle(Color.warning)
        } else if job.stage == .failed {
            Text(tr("작업을 마치지 못했어요. 원래 앱에서 실행 기록을 확인해 주세요.",
                    "Task failed. Check the original run in the provider app."))
        }
    }

    @ViewBuilder private var controls: some View {
        if let permission = state.permission {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("이번 작업을 허용할까요?", "Allow this action?")).font(.headline)
                if let reason = permission.reason { Text(reason) }
                ScrollView {
                    Text(permission.action).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 220)
                HStack {
                    Button(tr("거절", "Decline")) { state.control(approve: false) }
                    Button(tr("이번만 허용", "Allow once")) { state.control(approve: true) }.buttonStyle(.borderedProminent)
                }
            }.padding(16).background(Color.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }
        HStack {
            ProgressView().controlSize(.small)
            Text(job.webDelivery != nil ? tr("전송·답변 확인 중", "Sending and checking for a reply") : job.stage.label)
            Spacer()
            if job.webDelivery == nil && (job.turn != nil || job.assistant != .codex) && job.stage != .stopping {
                Button(tr("중지", "Stop")) { state.control() }
            }
        }
    }

    @ViewBuilder private var handoff: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("\(job.assistant.id)에서 직접 보내세요.", "Send from \(job.assistant.id).")).font(.headline)
            HStack {
                CopyButton(job.request ?? "", label: tr("요청 복사", "Copy request"))
                AssistantLink(identity: state.identity(job.assistant), assistant: job.assistant)
                if job.stage == .prepared {
                    Button(tr("보냈어요", "Mark as sent")) {
                        var sent = job
                        sent.created = job.started
                        sent.stage = .delivered
                        sent.updated = Date()
                        state.update(sent)
                    }
                }
            }
            .controlSize(.small)
            if job.stage == .delivered {
                Text(tr("결과 붙여넣기", "Paste result")).font(.headline)
                TextEditor(text: $result).frame(height: 150)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.line))
                Button(tr("결과 저장", "Save result")) {
                    var finished = job
                    finished.created = job.started
                    finished.stage = .finished
                    finished.updated = Date()
                    finished.result = result
                    state.update(finished)
                }.buttonStyle(.borderedProminent).disabled(result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

}

struct CopyButton: View {
    let text: String
    let label: String
    @State private var copied = false

    init(_ text: String, label: String = tr("복사", "Copy")) {
        self.text = text
        self.label = label
    }

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString(text, forType: .string)
        } label: {
            Label(copied ? tr("복사됨", "Copied") : label, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

private struct AnswerLookup: View {
    let state: Dashboard
    let job: Job
    @State private var loading = false
    @State private var checked = false
    @State private var answer: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if job.stage == .stopUnconfirmed {
                Text(tr("중지 응답을 받지 못했어요. 작업이 계속될 수 있어요.",
                        "No stop confirmation. The task may still be running.")).foregroundStyle(Color.warning)
            }
            Text(checked && answer == nil ? tr("일치하는 답변을 특정할 수 없어요.", "No unique answer found.") :
                    tr("다시 보내지 않고 기존 대화만 확인해요.", "Check the linked chat without resending."))
                .foregroundStyle(Color.quiet)
            if loading {
                ProgressView().controlSize(.small)
            } else if let answer {
                Answer(text: answer).equatable()
                HStack {
                    Button(tr("취소", "Cancel")) { self.answer = nil; checked = false }
                    Button(tr("이 답변 연결", "Link this answer")) { state.acceptAnswer(answer, for: job) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Button(tr("기존 답변 찾기", "Find existing answer")) {
                    loading = true
                    Task {
                        answer = await state.lookupAnswer(job)
                        checked = true
                        loading = false
                    }
                }.disabled(state.active != nil)
            }
        }
    }
}
