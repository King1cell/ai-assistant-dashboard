import SwiftUI

extension ModelSettings {
    var title: String {
        switch modelID {
        case "": tr("모델 미확인", "Model unknown")
        case "gpt-6.3-astra": "GPT-6.3 Astra"
        case "gemini-4-neon": "Gemini 4 Neon"
        case "gemini-4-argon": "Gemini 4 Argon"
        case "claude-opus-5": "Claude Opus 5"
        case "claude-opus-5-5", "claude-opus-5.5": "Claude Opus 5.5"
        case "claude-fable-5-2", "claude-fable-5.2": "Claude Fable 5.2"
        default: model
        }
    }

    var reasoning: String {
        let value: String
        switch effort.lowercased() {
        case "none": value = tr("없음", "None")
        case "minimal": value = tr("최소", "Minimal")
        case "low": value = tr("낮음", "Low")
        case "medium": value = tr("중간", "Medium")
        case "high": value = tr("높음", "High")
        case "xhigh": value = tr("매우 높음", "Extra high")
        case "max": value = tr("최대", "Max")
        case "": value = tr("미확인", "Unknown")
        default: value = effort
        }
        return tr("추론 ", "Reasoning ") + value
    }

    var access: String {
        switch agent {
        case .codex:
            if sandbox == nil && approval == nil { return tr("세션에서 권한 확인", "Check session access") }
            let scope: String
            switch sandbox {
            case "workspaceWrite", "workspace-write": scope = tr("프로젝트 편집", "Workspace write")
            case "readOnly", "read-only": scope = tr("읽기 전용", "Read only")
            case "dangerFullAccess", "danger-full-access": scope = tr("전체 접근", "Full access")
            default: scope = sandbox ?? tr("권한 미확인", "Access unknown")
            }
            let policy: String
            switch approval {
            case "on-request": policy = tr("요청 시 승인", "On request")
            case "never": policy = tr("승인 요청 없음", "Never ask")
            case "untrusted": policy = tr("신뢰한 명령만 자동", "Trusted commands only")
            case "on-failure": policy = tr("실패 시 승인", "On failure")
            default: policy = approval ?? tr("승인 방식 미확인", "Approval unknown")
            }
            return scope + " · " + policy
        case .claude:
            let mode: String
            switch approval {
            case "auto": mode = tr("자동 심사", "Auto review")
            case "acceptEdits": mode = tr("편집 자동 허용", "Accept edits")
            case "plan": mode = tr("계획 모드", "Plan mode")
            case "bypassPermissions": mode = tr("권한 확인 생략", "Bypass permissions")
            case "dontAsk": mode = tr("미허용 도구 차단", "Deny unapproved tools")
            case "default": mode = tr("기본 승인", "Default approval")
            default: mode = approval ?? tr("승인 방식 미확인", "Approval unknown")
            }
            return mode + (customRules ? tr(" · 별도 규칙", " · Custom rules") : "")
        case .gemini:
            if commandWildcard { return tr("모든 명령 허용 규칙", "Allow-all command rule") }
            if customRules { return tr("도구별 권한 규칙", "Per-tool rules") }
            return approval ?? tr("권한 미확인", "Access unknown")
        default: return ""
        }
    }

    var detail: String { reasoning + " · " + access }
    var summary: String { title + " · " + detail }
    var raw: String { [model, effort, sandbox, approval].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
    var needsAccessCheck: Bool { agent == .codex && (sandbox == nil || approval == nil) }
}

struct ModelPicker: View {
    let state: Dashboard
    let select: (Assistant?) -> Void
    let plan: () -> Void
    @State private var hover: Assistant?
    @FocusState private var focused: Assistant?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(tr("메인 선택", "Choose lead")).font(.headline)
                Spacer()
                if state.checking { ProgressView().controlSize(.small) }
                Button { Task { await state.loadModels(force: true) } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }.disabled(state.checking).accessibilityLabel(tr("모델 설정 새로고침", "Refresh model settings"))
            }.padding(.horizontal, 9)
            Button { select(nil) } label: {
                HStack {
                    Label(tr("자동 배분", "Auto assign"), systemImage: "sparkles")
                    Spacer()
                    if state.draft.automatic {
                        if state.draft.valid, let lead = state.recipient {
                            Text(state.name(lead)).foregroundStyle(Color.quiet)
                        }
                        check
                    }
                }.padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
            }
            .accessibilityAddTraits(state.draft.automatic ? .isSelected : [])
            Divider()
            HStack {
                Text(tr("모델 및 권한", "Model and access"))
                Spacer()
                Text(tr("종합 지수", "Intelligence Index"))
            }.font(.caption).foregroundStyle(Color.quiet).padding(.horizontal, 10).padding(.top, 3)
            ForEach(PlanAccess.agents) { agent in
                choice(agent, settings: state.models[agent]?.settings)
            }
            HStack {
                Link("Artificial Analysis ↗", destination: URL(string: "https://artificialanalysis.ai/")!)
                    .help(tr("종합 지수 · 모델과 추론 강도가 일치할 때만 표시", "Intelligence Index · Exact model and effort only"))
                Text(tr("2026.12.18 기준", "Dec 18, 2026"))
                Spacer()
                if state.models[.codex]?.settings?.needsAccessCheck == true {
                    Button(tr("Codex 권한 확인", "Check Codex access")) {
                        Task { await state.checkCodexAccess() }
                    }.disabled(state.checking).foregroundStyle(Color.brand)
                        .help(tr("임시 세션에서 확인해요. 메시지는 보내지 않아요.", "Uses a temporary session without sending a message."))
                }
            }.font(.caption).foregroundStyle(Color.quiet).padding(.horizontal, 10).padding(.bottom, 4)
            Divider()
            ForEach(Assistant.allCases.filter(\.personal)) { agent in
                choice(agent, settings: nil)
            }
            Divider()
            Button(action: plan) {
                Label(state.draft.attachment == nil ? tr("협업 계획…", "Plan collaboration…") :
                        tr("협업 · 첨부 삭제 필요", "Team · Remove attachment first"), systemImage: "person.2")
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }.disabled(!state.canCompose || state.checking || state.draft.attachment != nil)
        }.buttonStyle(.plain).padding(10).frame(width: 430)
    }

    private var check: some View {
        Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(Color.brand)
    }

    private func choice(_ agent: Assistant, settings: ModelSettings?) -> some View {
        let selected = !state.draft.automatic && state.draft.assistant == agent
        let unavailable = state.exclusion(agent) ?? tr("설정 미확인", "Settings unavailable")
        let subtitle: String
        if agent.browserChat {
            subtitle = state.name(agent) == agent.id ? "Ego Lite" : (agent == .muse ? "Muse" : "Dots")
        } else {
            subtitle = agent == .duet && DuetApp.installed() != nil ? tr("Mac 앱", "Mac app") : tr("직접 전달", "Manual")
        }
        return Button { select(agent) } label: {
            HStack(spacing: 10) {
                Image(systemName: agent.symbol).frame(width: 18)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(state.name(agent)).fontWeight(.medium).lineLimit(1)
                        if let settings {
                            Text(settings.title + (agent == .gemini ? " · Antigravity" : ""))
                                .foregroundStyle(Color.quiet).lineLimit(1).truncationMode(.middle)
                        } else if agent.personal {
                            Text(subtitle).foregroundStyle(Color.quiet)
                        }
                    }
                    if !agent.personal {
                        if let settings {
                            HStack(spacing: 5) {
                                Text(settings.reasoning)
                                Text("·")
                                Text(settings.access).foregroundStyle(settings.commandWildcard ? Color.warning : Color.quiet)
                            }.font(.callout).foregroundStyle(Color.quiet)
                        } else {
                            Text(state.checking ? tr("확인 중…", "Checking…") : unavailable)
                                .font(.callout).foregroundStyle(Color.quiet)
                        }
                    }
                }
                Spacer(minLength: 0)
                if !agent.personal {
                    if selected { check }
                    Text(settings?.index.map(String.init) ?? "—").monospacedDigit().foregroundStyle(Color.quiet)
                        .accessibilityLabel(settings?.index.map { tr("종합 지수 \($0)", "Intelligence Index \($0)") } ??
                                            tr("비교 점수 없음", "No comparable score"))
                } else if selected { check }
            }
            .padding(.horizontal, 10).padding(.vertical, agent.personal ? 7 : 9)
            .background(selected ? Color.brand.opacity(0.10) : hover == agent ? Color.primary.opacity(0.06) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(settings?.raw ?? (agent.personal ? subtitle : unavailable))
        .onHover { inside in hover = inside ? agent : nil }
        .focused($focused, equals: agent)
        .onMoveCommand { direction in
            let items = Assistant.allCases
            guard let i = items.firstIndex(of: agent) else { return }
            if direction == .down { focused = items[(i + 1) % items.count] }
            if direction == .up { focused = items[(i + items.count - 1) % items.count] }
        }
    }
}
