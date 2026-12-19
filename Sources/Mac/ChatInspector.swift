import SwiftUI

struct ChatInspector: View {
    let state: Dashboard
    @State private var expanded = false

    var body: some View {
        let chat = state.chat
        VStack(spacing: 0) {
            HStack {
                Text(tr("진행 상황", "Progress")).font(.headline)
                if state.isWorking {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().scaledToFit().frame(width: 30, height: 30)
                        .accessibilityLabel(tr("Moa 작업 중", "Moa is working"))
                }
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
        }.background(Color.panel)
            .onChange(of: state.chatID) { _, _ in expanded = false }
    }

    @ViewBuilder private func progress(_ chat: Conversation?) -> some View {
        if let chat {
            VStack(alignment: .leading, spacing: 14) {
                let limit = chat.last.coordination == nil ? 3 : 4
                let visible = chat.turns.suffix(expanded ? chat.turns.count : limit)
                ForEach(visible.reversed()) { job in
                    Button {
                        state.selected = job.id
                        state.scrollRequest += 1
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: job.assistant.symbol).foregroundStyle(job.stage.active ? Color.brand : Color.primary)
                                if let role = job.coordination?.role {
                                    Text(role.label).font(.caption).foregroundStyle(Color.brand)
                                }
                                if let number = job.step?.number { Text("\(number)").foregroundStyle(Color.quiet) }
                                Text(state.name(job.assistant)).fontWeight(.medium).lineLimit(1)
                                Spacer(minLength: 3)
                                Status(stage: job.stage)
                            }
                            Text(job.title).foregroundStyle(Color.quiet).lineLimit(1)
                            if let part = job.coordination, part.role != .review {
                                Text(part.reason).foregroundStyle(Color.quiet).font(.caption).lineLimit(2)
                            }
                            if job.stage.active {
                                HStack {
                                    ProgressView().controlSize(.mini)
                                    Text(job.started, style: .timer).monospacedDigit()
                                }.font(.callout).foregroundStyle(Color.quiet)
                            }
                            if let usage = job.usage {
                                if let written = usage.cacheWrite, written > 0 {
                                    Text(tr("캐시 쓰기 ", "Cache write ") + written.formatted()).font(.caption).foregroundStyle(Color.quiet)
                                }
                                Text(tr("입력 ", "In ") + usage.input.formatted() +
                                     tr("  ·  출력 ", "  ·  Out ") + usage.output.formatted())
                                    .font(.caption).monospacedDigit().foregroundStyle(Color.quiet)
                            }
                        }.padding(10).contentShape(Rectangle())
                            .background(Color.raised, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.line))
                    }.buttonStyle(.plain).help(tr("메시지 보기", "Show message"))
                }
                if chat.turns.count > limit {
                    Button(expanded ? tr("접기", "Show less") : tr("이전 작업 \(chat.turns.count - limit)건", "Earlier tasks · \(chat.turns.count - limit)")) {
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
        let tasks = (chat?.turns ?? []).filter(\.countsAsSubmission)
        let auxiliary = chat?.auxiliary(in: state.records) ?? []
        return VStack(alignment: .leading, spacing: 13) {
            Text(tr("대화 사용량", "Chat usage")).font(.headline)
            if tasks.isEmpty {
                Text(tr("보고된 사용량 없음", "No usage reported")).foregroundStyle(Color.quiet)
            } else {
                UsageSummary(entries: UsageLedger(tasks).entries)
            }
            if !auxiliary.isEmpty {
                DisclosureGroup(tr("부가 호출 \(auxiliary.count)건", "Auxiliary runs · \(auxiliary.count)")) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("관찰을 허용한 폴더 기준", "Observed folders only")).font(.caption).foregroundStyle(Color.quiet)
                        UsageSummary(entries: UsageLedger(auxiliary).entries)
                        ForEach(auxiliary) { job in
                            Button { state.showJob(job) } label: {
                                Label(job.auxiliary?.source.id ?? job.title, systemImage: "arrow.up.right").lineLimit(1)
                                if job.usage == nil { Text(tr("미보고", "Unreported")) }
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
                let limits = state.limits(for: agent)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: agent.symbol).frame(width: 16)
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
