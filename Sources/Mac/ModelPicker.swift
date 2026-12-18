import SwiftUI

extension ModelSettings {
    var title: String {
        if modelID.isEmpty { return tr("모델 미확인", "Model unknown") }
        return ModelChoice(agent: agent, model: model, effort: effort).title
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
        case "ultra": value = tr("울트라", "Ultra")
        case "persistent": value = tr("지속", "Persistent")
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

extension ModelChoice {
    var title: String {
        let parts = base.split(separator: "-").map(String.init)
        switch agent {
        case .claude where parts.count >= 3:
            return parts[1].capitalized + " " + parts.dropFirst(2).prefix(2).filter { $0.count < 8 }.joined(separator: ".")
        case .gemini: return parts.map { $0.capitalized }.joined(separator: " ")
        case .codex where parts.first == "gpt":
            return "GPT-" + parts.dropFirst().map { $0.capitalized }.joined(separator: " ")
        default: return base
        }
    }
}

struct ModelPicker: View {
    let state: Dashboard
    let select: (Assistant?) -> Void
    let plan: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var catalog: [Assistant: [ModelOption]] { state.modelOptions }
    @State private var loading = false
    @State private var hover: String?
    @State private var current: ModelOption?
    @State private var position = 0.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let current, let settings = state.models[current.agent]?.settings {
                detail(current, settings).transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                list.transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(width: 312, height: 406, alignment: .topLeading).clipped()
        .padding(12)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: current)
        .task(id: state.draftPath) { await load() }
    }

    private func shortName(_ agent: Assistant) -> String {
        let name = state.name(agent)
        guard name == agent.id else { return name }
        switch agent {
        case .dots: return "Dots"
        case .muse: return "Muse"
        case .duet: return "Duet"
        default: return name
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("메인 선택", "Choose lead")).font(.headline)
                Spacer()
                if loading || state.checking { ProgressView().controlSize(.small) }
                Button { Task { await load(force: true) } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }.disabled(loading || state.checking).accessibilityLabel(tr("새로고침", "Refresh"))
            }.padding(.horizontal, 9)
            row("auto", tr("자동 배분", "Auto assign"), "sparkles", state.draft.automatic) { select(nil) }
            Divider()
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(options) { item in
                        let selected = !state.draft.automatic && state.draft.assistant == item.agent &&
                            (state.draft.choice?.base ?? state.models[item.agent]?.settings?.modelID) == item.base
                        row(item.id, item.name, item.agent.symbol, selected, detail: true) {
                            let picked = state.draft.choice
                            let active = picked?.base == item.base ? picked?.effort : state.models[item.agent]?.settings?.effort
                            position = Double(item.efforts.firstIndex(of: active ?? "") ??
                                              item.efforts.firstIndex(of: item.preferred) ?? 0)
                            current = item
                        }
                    }
                    if loading && options.isEmpty {
                        ProgressView().controlSize(.small).padding(.top, 24)
                    }
                    if !loading && !state.checking {
                        ForEach(PlanAccess.agents.filter { catalog[$0]?.isEmpty != false }) { agent in
                            let name = state.models[agent]?.settings?.title ?? agent.id
                            row(agent.id, name, agent.symbol, !state.draft.automatic && state.draft.assistant == agent) {
                                state.draft.choice = nil
                                select(agent)
                            }.help(state.exclusion(agent) ?? tr("기존 앱 설정 사용", "Use app defaults"))
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 4) {
                ForEach(Assistant.allCases.filter(\.personal)) { agent in
                    row(agent.id, shortName(agent), agent.symbol, !state.draft.automatic && state.draft.assistant == agent) {
                        select(agent)
                    }.help(state.name(agent))
                }
            }
            Divider()
            Button(action: plan) {
                Label(state.draft.attachment == nil ? tr("협업 계획…", "Plan collaboration…") :
                        tr("협업 · 첨부 삭제 필요", "Team · Remove attachment first"), systemImage: "person.2")
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                    .contentShape(Rectangle())
            }.disabled(!state.canCompose || state.checking || state.draft.attachment != nil)
        }.buttonStyle(.plain)
    }

    private var options: [ModelOption] {
        let all = PlanAccess.agents.flatMap { catalog[$0] ?? [] }
        let first = PlanAccess.agents.compactMap { catalog[$0]?.first }
        let defaults = all.filter { $0.base == state.models[$0.agent]?.settings?.modelID && !first.contains($0) }
        let pinned = first + defaults
        return pinned + all.filter { !pinned.contains($0) }
    }

    private func row(_ id: String, _ name: String, _ icon: String, _ selected: Bool,
                     detail: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).frame(width: 16)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                if detail { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet) }
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(selected ? Color.brand.opacity(0.10) : hover == id ? Color.primary.opacity(0.06) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : []).onHover { hover = $0 ? id : nil }
    }

    private func detail(_ item: ModelOption, _ defaults: ModelSettings) -> some View {
        let level = item.efforts.isEmpty ? "" : item.efforts[min(Int(position), item.efforts.count - 1)]
        let choice = item.selection(level)
        var effective = defaults
        effective.model = choice.model
        effective.effort = level
        return VStack(alignment: .leading, spacing: 18) {
            Button(tr("모델 목록", "Models"), systemImage: "chevron.left") { current = nil }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.title2.bold())
                Text(item.agent == .gemini ? "Gemini · Antigravity" : item.agent.id).foregroundStyle(Color.quiet)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text(level.isEmpty ? tr("추론 · 모델 기본값", "Reasoning · Model default") : effective.reasoning).font(.headline)
                if item.efforts.count > 1 {
                    Slider(value: $position, in: 0...Double(item.efforts.count - 1), step: 1)
                        .accessibilityLabel(tr("추론 강도", "Reasoning effort")).accessibilityValue(effective.reasoning)
                    HStack {
                        Text(item.efforts.first ?? "")
                        Spacer()
                        Text(item.efforts.last ?? "")
                    }.font(.caption).foregroundStyle(Color.quiet)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("접근 권한", "Access")).font(.headline)
                if effective.needsAccessCheck {
                    Button(tr("세션 권한 확인", "Check session access")) {
                        Task { await state.checkCodexAccess() }
                    }.disabled(state.checking)
                } else {
                    Text(effective.access).foregroundStyle(effective.commandWildcard ? Color.warning : Color.quiet)
                }
            }
            Spacer(minLength: 4)
            Button(tr("이 대화에 적용", "Apply to this chat")) {
                state.draft.choice = choice
                select(item.agent)
            }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                .disabled(state.checking)
        }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load(force: Bool = false) async {
        guard let path = state.draftPath, !loading else { return }
        loading = true
        defer { loading = false }
        while state.checking {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        await state.loadModels(force: force)
        guard !Task.isCancelled, state.draftPath == path else { return }
        let folder = URL(fileURLWithPath: path)
        let connected = PlanAccess.agents.filter { state.models[$0]?.settings != nil }
        await withTaskGroup(of: (Assistant, [ModelOption]).self) { group in
            for agent in connected where catalog[agent]?.isEmpty != false {
                group.addTask { (agent, (try? await ModelOption.load(agent, folder: folder)) ?? []) }
            }
            for await (agent, options) in group {
                guard !Task.isCancelled, path == state.draftPath else { return }
                state.modelOptions[agent] = options
            }
        }
    }
}
