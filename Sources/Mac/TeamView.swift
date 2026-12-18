import SwiftUI

private let providers: [Assistant] = [.claude, .codex, .gemini]

struct PlanEditor: View {
    let state: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var plan: WorkPlan
    @State private var id = UUID()
    @State private var error = false

    init(state: Dashboard) {
        self.state = state
        let text = state.draft.request
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let tasks = (2...3).contains(lines.count) ? lines : [text, ""]
        let available = providers.filter { state.exclusion($0) == nil }
        let steps = tasks.enumerated().map { index, task in
            let suggestion = Assistant.recommended(for: task, among: available)
            return WorkPlan.Part(agent: task.isEmpty ? providers[index] : suggestion ?? providers[index], task: task)
        }
        _plan = State(initialValue: WorkPlan(goal: String((lines.first ?? "").prefix(80)), steps: steps))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(tr("새 협업", "New collaboration"), systemImage: "person.2").font(.title2.bold())
            Text(state.draftPath ?? "").lineLimit(1).truncationMode(.middle).foregroundStyle(Color.quiet)
            HStack {
                Text(tr("대화 제목", "Chat title"))
                TextField(tr("이 기기에만 저장", "Local only"), text: $plan.goal)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(plan.steps.indices, id: \.self) { index in
                        part(index)
                    }
                    if plan.steps.count == 2 {
                        Button(tr("단계 추가", "Add step"), systemImage: "plus") {
                            let used = plan.steps.map(\.agent)
                            plan.steps.append(.init(agent: providers.first { !used.contains($0) } ?? .codex, task: ""))
                        }
                    }
                }.padding(2)
            }
            Text(tr("제목은 전송하지 않아요. 등록 후 요청과 공유할 답변을 검토하세요.",
                    "The title stays local. Review requests and linked answers after saving.")).foregroundStyle(Color.quiet)
            if error { Text(tr("프로젝트와 입력을 확인하세요.", "Check the project and requests.")).foregroundStyle(Color.warning) }
            HStack {
                Spacer()
                Button(tr("취소", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("계획 등록", "Save plan")) {
                    do {
                        try state.registerPlan(plan, id: id, project: state.draftPath ?? "")
                        dismiss()
                    } catch { self.error = true }
                }.buttonStyle(.borderedProminent).disabled(!plan.valid || !state.canCompose || state.checking)
            }
        }.padding(24).frame(width: 555, height: 575)
    }

    private func part(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Picker(tr("\(i + 1)단계", "Step \(i + 1)"), selection: $plan.steps[i].agent) {
                    ForEach(providers) { agent in
                        Text(agent == .gemini ? "Gemini · Antigravity" : agent.id).tag(agent)
                    }
                }.fixedSize()
                Spacer()
                Button(tr("담당 추천", "Suggest")) {
                    let eligible = providers.filter { state.exclusion($0) == nil }
                    if let agent = Assistant.recommended(for: plan.steps[i].task, among: eligible) {
                        plan.steps[i].agent = agent
                    }
                }.buttonStyle(.borderless).disabled(plan.steps[i].task.isEmpty)
                if i == 2 {
                    Button(tr("삭제", "Remove")) { plan.steps.removeLast() }.buttonStyle(.borderless)
                }
            }
            TextField(tr("이 담당에게 보낼 요청", "Request for this assistant"), text: $plan.steps[i].task, axis: .vertical)
                .lineLimit(2...5)
            if i > 0 {
                HStack {
                    Text(tr("함께 전달", "Include")).foregroundStyle(Color.quiet)
                    ForEach(1..<(i+1), id: \.self) { n in
                        Toggle(tr("\(n)단계 답변", "Step \(n) answer"), isOn: Binding(
                            get: { plan.steps[i].after.contains(n) },
                            set: { on in
                                plan.steps[i].after.removeAll { $0 == n }
                                if on { plan.steps[i].after.append(n); plan.steps[i].after.sort() }
                            }))
                    }
                }
            }
        }
    }
}

struct TeamOverview: View {
    let state: Dashboard
    let group: UUID
    @State private var sheet = false

    var body: some View {
        let rows = state.planRows(group)
        let submitted = rows.filter(\.countsAsSubmission).count
        HStack {
            Label(tr("협업 · \(submitted)/\(rows.count)회 제출", "Team · \(submitted)/\(rows.count) sent"),
                  systemImage: "person.2")
            Spacer()
            if rows.contains(where: { $0.stage == .requested }) {
                Button(tr("남은 단계 검토", "Review remaining")) { sheet = true }
                    .disabled(!state.canCompose || state.checking).buttonStyle(.borderedProminent)
            }
        }.padding(.horizontal, 20).padding(.vertical, 9).background(Color.panel)
            .sheet(isPresented: $sheet) { TeamApproval(state: state, rows: rows) }
    }
}

struct TeamApproval: View {
    let state: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var review: TeamReview
    @State private var approved = false

    init(state: Dashboard, rows: [Job]) {
        self.state = state
        _review = State(initialValue: TeamReview(rows: rows))
    }

    var body: some View {
        let count = review.prepared.count
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("협업 검토", "Review collaboration")).font(.title2.bold())
            Text(review.rows.first?.project ?? "").lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            if let from = review.rows.first?.delegation?.from {
                Text(tr("요청자가 표시한 출처 · ", "Declared caller · ") + from.id)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    ForEach(review.rows) { row in
                        let agent = review.prepared[row.id]
                        Divider()
                        Text("\(row.step?.number ?? 0) · " + row.assistant.id).font(.headline)
                        if let reason = review.reasons[row.id] {
                            Text(reason).foregroundStyle(Color.warning)
                        } else {
                            Text(agent?.label ?? row.stage.label).foregroundStyle(Color.quiet)
                        }
                        Text(row.request ?? "").textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        ForEach(row.stage == .requested ? (row.step?.after ?? []) : [], id: \.self) { n in
                            let source = review.rows.first { $0.step?.number == n }
                            if let answer = source?.result {
                                DisclosureGroup(tr("\(n)단계 답변 전달", "Include step \(n) answer")) {
                                    Text(answer).textSelection(.enabled)
                                }
                            } else {
                                Label(tr("\(n)단계 완료 시 답변 전문 전달", "Share step \(n)’s full answer when ready"),
                                      systemImage: "arrow.turn.down.right")
                            }
                        }
                    }
                }
            }
            if review.prepared.values.contains(where: \.commandWildcard) { CommandPolicyNotice() }
            Text(tr("순서대로 각 1회 · 자동 재시도 없음\n미리 허용한 도구는 확인 없이 실행될 수 있어요.",
                    "One turn per step, in order. No retries.\nPre-approved tools may run without prompting."))
                .foregroundStyle(Color.quiet)
            HStack {
                if review.checking { ProgressView().controlSize(.small) }
                Spacer()
                Button(tr("닫기", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                let runTitle = count == 0 ? tr("실행", "Run") : tr("최대 \(count)회 실행", "Run up to \(count) turns")
                Button(runTitle) {
                    approved = true
                    dismiss()
                    Task { await state.runPlan(review) }
                }.buttonStyle(.borderedProminent)
                    .disabled(count == 0 || review.checking || !state.canCompose || state.checking)
            }
        }.padding(24).frame(width: 555, height: 555)
            .task { await review.prepare(in: state) }
            .onDisappear { if !approved { review.discard() } }
    }
}
