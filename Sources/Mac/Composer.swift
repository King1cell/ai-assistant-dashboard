import SwiftUI

struct CommandPolicyNotice: View {
    var body: some View {
        Label(tr("Antigravity에 모든 명령 허용 규칙이 있어요. 별도 확인·차단 규칙이 우선해요.",
                 "Antigravity allows all commands unless a review or deny rule applies."),
              systemImage: "exclamationmark.triangle")
            .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.warning)
    }
}

struct ChatInput: View {
    @Bindable var state: Dashboard
    @FocusState private var writing: Bool
    @State private var planning = false
    @State private var choosing = false

    var body: some View {
        let route = state.draft.automatic ? state.automaticRoute : nil
        let recipient = state.draft.automatic ? route?.agent : state.draft.assistant
        let ready = state.canCompose && !state.checking && state.draft.valid && recipient != nil
        let automaticTitle = state.draft.valid ? route.map { tr("자동 · ", "Auto · ") + ($0.choice?.title ?? $0.agent.id) } : nil
        VStack(alignment: .leading, spacing: 12) {
            if let file = state.draft.attachment {
                HStack {
                    Label(file.name, systemImage: "doc.text").lineLimit(1)
                    Button { state.draft.attachment = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(tr("첨부 삭제", "Remove attachment"))
                }.foregroundStyle(Color.quiet)
            }
            TextField(tr("메시지 입력", "Message an assistant"), text: $state.draft.request, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 15)).lineLimit(2...7)
                .focused($writing).onSubmit { if ready { state.beginReview() } }
                .accessibilityLabel(tr("메시지 입력", "Message an assistant"))
                .onChange(of: state.focusRequest) { _, _ in writing = !state.sample }
                .onAppear { writing = !state.sample }
            if let error = state.draftError, !state.composing {
                Text(error).foregroundStyle(Color.warning)
            } else if state.draft.request.utf8.count > 32768 {
                Text(tr("요청은 32KB까지 쓸 수 있어요.", "Requests are limited to 32 KB.")).foregroundStyle(Color.warning)
            } else if recipient == nil {
                if state.checking {
                    Text(tr("모델과 한도 확인 중…", "Checking models and quotas…")).foregroundStyle(Color.quiet)
                } else {
                    Text(tr("자동 배분할 모델이 없어요. ⌘R로 새로고침하거나 직접 선택하세요.",
                            "No eligible lead. Refresh with ⌘R or choose manually.")).foregroundStyle(Color.warning)
                }
            } else if let active = state.active, let job = state.records.first(where: { $0.id == active }) {
                Button { state.showJob(job) } label: {
                    Label(state.name(job.assistant) + " · " + job.stage.label, systemImage: "arrow.up.right.circle")
                }.buttonStyle(.borderless)
            }
            HStack(spacing: 12) {
                Menu {
                    if state.draftPath == state.general {
                        Button(tr("첨부할 프로젝트 추가", "Add project to attach files")) { state.chooseFolder() }
                    } else {
                        Button(tr("문서 첨부", "Attach file")) { state.attach() }
                    }
                    if state.draftPath == state.example.path {
                        Button(tr("예시 회의록", "Sample notes")) { state.attach(example: true) }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 15)).frame(width: 29, height: 29)
                        .background(Color.primary.opacity(0.055), in: Circle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(tr("첨부", "Attach")).help(tr("문서 첨부", "Attach file"))
                assistantMenu(automaticTitle: automaticTitle ?? tr("자동 배분", "Auto assign"))
                if state.draft.automatic || !state.draft.assistant.personal {
                    Toggle(isOn: $state.draft.collaborate) {
                        Label(tr("자동 협업", "Auto team"), systemImage: state.draft.collaborate ? "checkmark.circle.fill" : "person.2")
                    }.toggleStyle(.button).buttonStyle(.borderless)
                        .foregroundStyle(state.draft.collaborate ? Color.brand : Color.quiet)
                        .help(tr("메인이 필요할 때만 다른 비서에게 맡겨요.", "Let the lead delegate when useful."))
                }
                Spacer(minLength: 0)
                if let agent = recipient, state.chat?.previousSession(for: agent) != nil {
                    Menu {
                        Button(tr("세션 이어서", "Resume session")) { state.draft.freshSession = false }
                        Button(tr("새 세션", "New session")) { state.draft.freshSession = true }
                    } label: {
                        Label(state.draft.freshSession ? tr("새 세션", "New session") : tr("이어서", "Resume"),
                              systemImage: state.draft.freshSession ? "plus.bubble" : "arrow.uturn.right")
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Button { state.beginReview() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ready ? Color.white : Color.surface).frame(width: 33, height: 33)
                        .background(ready ? Color.brandFill : Color.primary.opacity(0.23), in: Circle())
                        .contentShape(Circle())
                }.buttonStyle(.plain).disabled(!ready).keyboardShortcut(.return, modifiers: .command)
                    .accessibilityLabel(tr("전송 전 확인", "Review before sending"))
                    .help(tr("전송 전 확인 ⌘↩", "Review before sending ⌘↩"))
            }
        }.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
            .background(Color.raised, in: RoundedRectangle(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(writing ? Color.brand.opacity(0.72) : Color.primary.opacity(0.18)))
            .shadow(color: .black.opacity(0.055), radius: 9, y: 3)
            .disabled(state.sample || !state.storageReady)
            .task(id: state.draftPath) { await state.loadModels() }
            .onChange(of: state.checking) { _, busy in
                if !busy && state.models.isEmpty { Task { await state.loadModels() } }
            }
            .sheet(isPresented: $planning) { PlanEditor(state: state) }
    }

    private func assistantMenu(automaticTitle: String) -> some View {
        Button { choosing = true } label: {
            let title = state.draft.automatic ? automaticTitle :
                (state.draft.collaborate ? tr("메인 · ", "Lead · ") : "") + manualTitle
            HStack(spacing: 5) {
                Label(title, systemImage: state.draft.automatic ? "sparkles" : state.draft.assistant.symbol)
                    .lineLimit(1).fontWeight(.medium)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }
        }.buttonStyle(.borderless).frame(maxWidth: 175, alignment: .leading)
            .accessibilityLabel(tr("메인 선택", "Choose lead"))
            .accessibilityValue(state.draft.automatic ? automaticTitle : manualTitle)
            .popover(isPresented: $choosing, arrowEdge: .top) {
                ModelPicker(state: state, select: select) {
                    choosing = false
                    planning = true
                }
            }
    }

    private var manualTitle: String {
        state.draft.choice?.title ?? state.models[state.draft.assistant]?.settings?.title ?? state.name(state.draft.assistant)
    }

    private func select(_ agent: Assistant?) {
        choosing = false
        state.draft.automatic = agent == nil
        if agent == nil || agent?.personal == true { state.draft.choice = nil }
        if let agent {
            state.draft.assistant = agent
            if agent.personal { state.draft.collaborate = false }
        }
        state.draft.freshSession = false
        writing = true
    }
}

// Review a fixed destination and the exact outbound payload. Only Assign submits a turn.
struct Composer: View {
    @Bindable var state: Dashboard

    var body: some View {
        let agent = state.draft.assistant
        VStack(alignment: .leading, spacing: state.cooperating ? 11 : 16) {
            HStack {
                Avatar(assistant: agent, picture: state.identity(agent).avatar)
                VStack(alignment: .leading, spacing: 4) {
                    Text((state.cooperating ? tr("메인 · ", "Lead · ") : "") + state.name(agent) +
                         (agent == .gemini ? " · Antigravity" : "")).font(.title3.bold())
                    Text(state.draftPath ?? "").lineLimit(1).truncationMode(.middle).help(state.draftPath ?? "")
                        .font(.callout).foregroundStyle(Color.quiet)
                }
                Spacer()
                if state.checking || state.active != nil { ProgressView().controlSize(.small) }
            }
            if let step = state.reviewing?.step {
                Label(tr("협업 · \(step.number)단계만 실행", "Team · Run only step \(step.number)"), systemImage: "person.2")
            } else if let from = state.reviewing?.delegation?.from {
                Label(from.id + tr("에서 위임 · 요청 원문만 전달", " handoff · Exact request only"), systemImage: "lock")
            } else if state.draft.automatic {
                HStack {
                    Label(tr("자동 배분 · ", "Auto · ") + state.routingReason, systemImage: "sparkles")
                        .foregroundStyle(Color.brand)
                    Spacer()
                    ForEach([Assistant.codex, .claude, .gemini]) { other in
                        if let reason = state.exclusion(other) {
                            Text(other.id + " · " + reason).font(.caption).foregroundStyle(Color.quiet)
                        }
                    }
                }
            }
            if state.prior != nil {
                Label(tr("이 비서의 기존 세션에서 계속", "Continue this assistant’s session"), systemImage: "arrow.uturn.right")
            }
            if let answer = state.shareable {
                if answer.utf8.count <= 65536 {
                    Toggle(tr("직전 답변 함께 보내기", "Include the previous response"), isOn: $state.shareAnswer)
                } else {
                    Text(tr("직전 답변이 64KB를 넘어요. 필요한 부분만 복사하세요.", "Copy an excerpt of the previous answer (over 64 KB)."))
                }
            }
            if agent.personal && !state.identity(agent).instructions.isEmpty {
                Toggle(tr("이 비서의 지침 포함", "Include this assistant’s instructions"), isOn: $state.includeInstructions)
            }
            ScrollView {
                Text(state.deliveryText).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }.frame(height: state.cooperating ? 90 : 132).background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(tr("보낼 내용", "Message preview"))
            if agent.browserChat {
                if let destination = state.browserDestination, LocalTool.egoBrowser != nil {
                    InfoLine(agent.id, "Ego Lite · " + (destination.profile ?? tr("기본 프로필", "Default profile")))
                    Text(tr("연결한 기존 대화로 보내요. 새 프로젝트에서도 같은 비서의 대화가 이어져요.",
                            "Sends to the linked conversation. The same assistant history is shared across projects."))
                        .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(agent == .muse ? tr("에고라이트 설치와 비서 설정의 프로필을 확인하세요.",
                                              "Check Ego Lite and the profile in Assistant settings.") :
                            tr("에고라이트 설치와 Dots 개별 대화 주소를 확인하세요.",
                               "Check Ego Lite and the specific Dots conversation link."))
                        .foregroundStyle(Color.warning)
                }
            } else if agent == .duet, let duet = DuetApp.installed(), duet.draftService != nil {
                Label(tr("Duet 앱에서 초안을 확인하고 직접 보내세요.",
                         "Review and send the draft in Claude Duet."), systemImage: "macwindow")
                    .foregroundStyle(Color.quiet)
            } else if agent.personal {
                Text(tr("복사한 요청을 해당 앱에서 직접 보내세요.", "Copy the request and send it from the assistant’s app."))
                    .foregroundStyle(Color.quiet)
            } else if state.reviewed {
                settings
            }
            if state.cooperating && state.reviewed && !state.checking {
                CooperationOptions(state: state)
            }
            if let error = state.draftError { Text(error).foregroundStyle(Color.warning) }
            Divider()
            HStack {
                Text(state.cooperating && !state.helpers.isEmpty ?
                     tr("최대 \(min(4, state.helpers.count + 2))회 · 재시도 없음", "Up to \(min(4, state.helpers.count + 2)) turns · No retries") :
                     agent == .duet ? tr("자동 전송 없음", "Manual delivery") :
                        tr("1명 · 1회 실행 · 재시도 없음", "1 assistant · 1 run · No retries")).foregroundStyle(Color.quiet)
                Spacer()
                Button(tr("닫기", "Close")) { state.composing = false }.keyboardShortcut(.cancelAction)
                let duet = agent == .duet ? DuetApp.installed() : nil
                Button(duet?.draftService != nil ? tr("Duet에 초안 열기", "Open draft in Duet") :
                       agent.browserChat ? tr("보내기", "Send") : agent.personal ? tr("요청 준비", "Prepare") : tr("맡기기", "Assign")) {
                    Task { await state.send(duet: duet) }
                }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
                    .disabled(!state.canSubmit)
            }.controlSize(.large)
        }.padding(24).frame(width: 570)
            .disabled(state.active != nil).interactiveDismissDisabled(state.active != nil)
            .task { await state.review() }.onDisappear { state.closeComposer() }
    }

    private var helperAllowsCommands: Bool {
        state.helpers.contains { helper in
            if case .command(let review) = state.participants[helper]?.route { return review.commandWildcard }
            return false
        }
    }

    @ViewBuilder private var settings: some View {
        if let settings = state.reviewSettings {
            let subscription = state.commandReview?.subscription ?? state.inspection?.profile?.subscription
            if let subscription { InfoLine(tr("구독", "Subscription"), subscription) }
            InfoLine(tr("모델", "Model"), settings.title + " · " + settings.reasoning).help(settings.raw)
            InfoLine(tr("권한", "Access"), settings.access)
            if settings.commandWildcard || helperAllowsCommands { CommandPolicyNotice() }
            else if state.commandReview != nil || state.helpers.contains(.claude) {
                Text(tr("이미 허용한 도구는 확인 없이 실행될 수 있어요.",
                        "Tools already allowed by the provider may run without prompting."))
                    .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
        let limits = state.limits(for: state.draft.assistant)
        InfoLine(tr("남은 한도", "Remaining quota"), limits.isEmpty ? tr("미확인 · 직접 승인 필요", "Unknown · Confirm manually") :
                    limits.map(\.summary).joined(separator: " · "))
    }
}

struct InfoLine: View {
    let name: String
    let value: String
    init(_ name: String, _ value: String) { self.name = name; self.value = value }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text(name).foregroundStyle(Color.quiet).fixedSize()
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

private struct CooperationOptions: View {
    let state: Dashboard

    var body: some View {
        let main = state.draft.assistant
        let personal = [Assistant.dots, .muse].filter { state.participants[$0] != nil }
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            if state.participants[main]?.ready != true {
                Text(tr("메인 한도 미확인 · 새로고침하거나 자동 협업을 꺼 주세요.",
                        "Lead quota unavailable. Refresh or switch off Auto team.")).foregroundStyle(Color.warning)
            } else {
                Text(tr("참여 허용 · 남은 한도", "Allowed helpers · Remaining quota")).font(.headline)
                ForEach(PlanAccess.agents.filter { $0 != main }) { agent in
                    helper(agent)
                }
                Text(tr("필요할 때만 같은 프로젝트에서 최대 2명에게 맡겨요. 답변은 메인에게 전달해요.",
                        "Up to two helpers work in this project when needed. The lead receives their answers."))
                    .foregroundStyle(Color.quiet)
                if !personal.isEmpty {
                    HStack(spacing: 18) {
                        ForEach(personal) { helper($0) }
                    }
                    Text(tr("이번 요청만 허용 · 개인 비서의 기존 대화에 위임 내용이 남아요. 한도 미확인.",
                            "This request only. Tasks stay in the assistants’ existing chats. Quota unknown."))
                        .foregroundStyle(Color.quiet)
                }
            }
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private func helper(_ agent: Assistant) -> some View {
        let participant = state.participants[agent]
        let enabled = state.helperReady(agent)
        let label = enabled ? state.helperAllowance(agent).map {
            state.draft.automatic ? tr("최대 \($0)%", "Up to \($0)%") : "\($0)%"
        } ?? "" : tr("사용 불가", "Unavailable")
        return Toggle(isOn: Binding(
            get: { state.allowedHelpers.contains(agent) && enabled },
            set: { if $0 { state.allowedHelpers.insert(agent) } else { state.allowedHelpers.remove(agent) } }
        )) {
            if let settings = participant?.settings {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(state.name(agent)).fontWeight(.medium)
                        Text(state.draft.automatic ? tr("작업별 모델·강도 자동", "Auto model & effort") : settings.title)
                            .foregroundStyle(Color.quiet)
                        Spacer()
                        Text(label).monospacedDigit()
                    }
                    Text(state.draft.automatic ? settings.access : settings.detail)
                        .foregroundStyle(settings.commandWildcard ? Color.warning : Color.quiet)
                }.fixedSize(horizontal: false, vertical: true)
            } else { Text(state.name(agent) + (label.isEmpty ? "" : " · " + label)).monospacedDigit() }
        }
        .help(participant?.settings?.raw ?? state.name(agent))
        .toggleStyle(.checkbox).disabled(!enabled)
    }
}
