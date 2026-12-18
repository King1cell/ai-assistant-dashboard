import SwiftUI

struct ChatInspector: View {
    let state: Dashboard
    @State private var expanded = false

    var body: some View {
        let chat = state.chat
        VStack(spacing: 0) {
            HStack {
                Text(tr("진행 상황", "Progress")).font(.headline)
                Spacer()
                if state.checking {
                    ProgressView().controlSize(.small)
                } else {
                    Button { Task { await state.refresh() } } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 26, height: 26).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(state.sample || !state.storageReady)
                        .help(tr("새로고침 ⌘R", "Refresh ⌘R")).accessibilityLabel(tr("새로고침", "Refresh"))
                }
            }.padding(.horizontal, 18).frame(height: 55)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    progress(chat)
                    Divider()
                    activity(chat)
                    Divider()
                    quota
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Button { state.navigate(.usage) } label: {
                HStack {
                    Label(tr("전체 사용량", "All usage"), systemImage: "gauge.with.dots.needle.33percent")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }.padding(.horizontal, 18).frame(height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Color.quiet)
        }.background(Color.primary.opacity(0.012))
            .onChange(of: state.chatID) { _, _ in expanded = false }
    }

    @ViewBuilder private func progress(_ chat: Conversation?) -> some View {
        if let chat {
            VStack(alignment: .leading, spacing: 14) {
                let visible = chat.turns.suffix(expanded ? chat.turns.count : 3)
                ForEach(visible.reversed()) { job in
                    Button {
                        state.selected = job.id
                        state.scrollRequest += 1
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: job.assistant.symbol).foregroundStyle(job.assistant.tint)
                                Text(state.name(job.assistant)).fontWeight(.medium).lineLimit(1)
                                Spacer(minLength: 3)
                                Status(stage: job.stage)
                            }
                            Text(job.title).foregroundStyle(Color.quiet).lineLimit(1)
                            if job.stage.active {
                                HStack {
                                    ProgressView().controlSize(.mini)
                                    Text(job.started, style: .timer).monospacedDigit()
                                }.font(.callout).foregroundStyle(Color.quiet)
                            }
                            if let usage = job.usage {
                                Text(tr("입력 ", "In ") + usage.input.formatted() +
                                     tr("  ·  출력 ", "  ·  Out ") + usage.output.formatted())
                                    .font(.caption).monospacedDigit().foregroundStyle(Color.quiet)
                            }
                        }.padding(10).contentShape(Rectangle())
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11))
                    }.buttonStyle(.plain).help(tr("메시지 보기", "Show message"))
                }
                if chat.turns.count > 3 {
                    Button(expanded ? tr("접기", "Show less") : tr("이전 작업 \(chat.turns.count - 3)건", "Earlier tasks · \(chat.turns.count - 3)")) {
                        expanded.toggle()
                    }.buttonStyle(.borderless)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                Label(tr("시작 전", "Not started"), systemImage: "circle.dotted").foregroundStyle(Color.quiet)
                if let agent = state.recipient {
                    Text((state.draft.automatic ? tr("자동 배분", "Auto assign") : tr("직접 선택", "Selected")) +
                         (state.draft.valid || !state.draft.automatic ? " · " + state.name(agent) : ""))
                        .fontWeight(.medium)
                }
            }
        }
    }

    private func activity(_ chat: Conversation?) -> some View {
        let tasks = (chat?.turns ?? []).filter {
            !$0.assistant.manual && $0.stage != .requested && !($0.stage == .stopped && $0.profile == nil)
        }
        let auxiliary = chat?.auxiliary(in: state.records) ?? []
        return VStack(alignment: .leading, spacing: 13) {
            Text(tr("대화 사용량", "Chat usage")).font(.headline)
            if tasks.isEmpty {
                Text(tr("보고된 사용량 없음", "No usage reported")).foregroundStyle(Color.quiet)
            } else {
                UsageSummary(jobs: tasks)
            }
            if !auxiliary.isEmpty {
                DisclosureGroup(tr("부가 호출 \(auxiliary.count)건", "Auxiliary runs · \(auxiliary.count)")) {
                    VStack(alignment: .leading, spacing: 10) {
                        UsageSummary(jobs: auxiliary)
                        ForEach(auxiliary) { job in
                            Button { state.showJob(job) } label: {
                                Label(job.title, systemImage: "arrow.up.right").lineLimit(1)
                                Text(job.updated, style: .time)
                            }.buttonStyle(.borderless)
                        }
                    }.padding(.top, 10)
                }
            }
        }
    }

    private var quota: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("남은 한도", "Remaining quota")).font(.headline)
                Spacer()
                if let date = (state.inspection ?? state.lastCheck)?.checked {
                    Text(date, style: .time).font(.caption).foregroundStyle(Color.quiet)
                }
            }
            ForEach([Assistant.codex, .gemini, .claude]) { agent in
                let limits = agent == .codex ? (state.inspection ?? state.lastCheck)?.limits ?? [] :
                    agent == .gemini ? state.gemini : []
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: agent.symbol).foregroundStyle(agent.tint).frame(width: 16)
                        Text(agent.id).fontWeight(.medium)
                        Spacer(minLength: 0)
                        if limits.isEmpty {
                            Text(tr("미확인", "Unknown")).foregroundStyle(Color.quiet).font(.callout)
                        }
                    }
                    ForEach(limits) { limit in
                        HStack {
                            Text(limit.window).foregroundStyle(Color.quiet)
                            Spacer()
                            Text(limit.available).monospacedDigit().fontWeight(.medium)
                                .foregroundStyle(limit.remaining == 0 ? Color.warning : Color.primary)
                        }.padding(.leading, 23)
                    }
                }
            }
        }
    }
}

private struct UsageSummary: View {
    let jobs: [Job]
    var body: some View {
        let reported = jobs.compactMap(\.usage)
        VStack(alignment: .leading, spacing: 8) {
            if !reported.isEmpty {
                InfoLine(tr("입력", "Input"), tokens(reported.map(\.input)))
                InfoLine(tr("출력", "Output"), tokens(reported.map(\.output)))
                if reported.allSatisfy({ $0.cached != nil }) {
                    InfoLine(tr("캐시 읽기", "Cache read"), tokens(reported.compactMap(\.cached)))
                }
                if reported.allSatisfy({ $0.cacheWrite != nil }) && reported.contains(where: { ($0.cacheWrite ?? 0) > 0 }) {
                    InfoLine(tr("캐시 쓰기", "Cache write"), tokens(reported.compactMap(\.cacheWrite)))
                }
            }
            if reported.count < jobs.count {
                Text(tr("미확인 \(jobs.count - reported.count)건", "Unreported · \(jobs.count - reported.count)"))
                    .foregroundStyle(Color.quiet)
            }
        }
    }

    private func tokens(_ amounts: [Int]) -> String {
        amounts.reduce(0, +).formatted() + tr(" 토큰", " tokens")
    }
}
