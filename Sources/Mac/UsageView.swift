import SwiftUI

extension Limit {
    var window: String {
        if minutes == 10080 { return tr("주간", "Weekly") }
        if minutes % 60 == 0 { return tr("\(minutes / 60)시간", "\(minutes / 60)h") }
        return tr("\(minutes)분", "\(minutes)m")
    }
    var available: String {
        if let resets, resets <= Date() { return tr("다시 확인", "Refresh") }
        return "\(remaining)%"
    }
    var summary: String { window + " " + available }
}

struct UsageView: View {
    let state: Dashboard
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text(tr("사용량", "Usage")).font(.system(size: 23, weight: .bold))
                    Spacer()
                    if state.checking { ProgressView().controlSize(.small) }
                    if let date = (state.lastCheck ?? state.inspection)?.checked { Text(date, style: .time).foregroundStyle(Color.quiet) }
                    Button(tr("새로고침", "Refresh")) { Task { await state.refresh() } }.disabled(state.checking || state.sample)
                }
                ActivityUsage(state: state)
                Text(tr("남은 한도", "Remaining quota")).font(.title3.bold())
                ForEach([Assistant.codex, .gemini, .claude]) { assistant in
                    HStack(alignment: .top, spacing: 12) {
                        Avatar(assistant: assistant)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(assistant.id).font(.system(size: 15, weight: .semibold))
                            Text(source(assistant)).foregroundStyle(Color.quiet)
                            let limits = assistant == .codex ? (state.lastCheck ?? state.inspection)?.limits ?? [] : assistant == .gemini ? state.gemini : []
                            if limits.isEmpty {
                                Text(unavailable(assistant)).foregroundStyle(Color.quiet)
                            } else {
                                ForEach(limits) { limit in
                                    HStack(spacing: 16) {
                                        Text(limit.window).frame(width: 72, alignment: .leading)
                                        Text(limit.available).font(.headline).monospacedDigit().foregroundStyle(Color.brand)
                                        Spacer()
                                        if let date = limit.resets {
                                            Text(tr("갱신 ", "Resets ") + date.formatted(.dateTime.month().day().hour().minute()))
                                                .monospacedDigit().foregroundStyle(Color.quiet)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("앱 기록 · 모든 폴더", "App activity · All folders")).font(.headline)
                    InfoLine(tr("연결 확인", "Connection checks"), "\(state.workspace.lookups)")
                    InfoLine(tr("작업 제출 시도", "Submission attempts"), "\(state.workspace.submissions)")
                    Text(tr("사용량은 각 작업에서 확인하세요. 비서가 내부에서 모델을 부른 횟수는 알 수 없어요.",
                            "See each task for token usage. Internal model calls are unknown."))
                        .foregroundStyle(Color.quiet)
                }
            }.frame(maxWidth: 760).padding(36).frame(maxWidth: .infinity)
        }
    }

    func unavailable(_ assistant: Assistant) -> String {
        if state.checking { return tr("확인 중", "Checking") }
        switch assistant {
        case .codex:
            return LocalTool.codex == nil ? tr("데스크톱 앱을 찾을 수 없어요.", "Desktop app not found.")
                : tr("한도 응답 없음 · 로그인 확인", "No quota reported · Check sign-in")
        case .gemini:
            return LocalTool.antigravity == nil ? tr("Antigravity 연결 안 됨", "Antigravity not connected")
                : tr("한도 응답 없음 · Antigravity 확인", "No quota reported · Check Antigravity")
        default: return tr("세션에서 확인 불가", "Unavailable in session logs")
        }
    }

    func source(_ assistant: Assistant) -> String {
        switch assistant {
        case .codex: tr("Codex 데스크톱 · 계정 한도", "Codex desktop · Account limits")
        case .gemini: tr("Antigravity · Gemini 모델 공유", "Antigravity · Shared across Gemini models")
        default: tr("Claude Code · 로컬 세션", "Claude Code · Local sessions")
        }
    }
}

private struct ActivityUsage: View {
    let state: Dashboard
    @State private var extras = true

    var body: some View {
        let auxiliary = state.records.filter { $0.auxiliary != nil }
        let tasks = state.mainTasks.filter {
            !$0.assistant.manual && $0.stage != .requested && !($0.stage == .stopped && $0.profile == nil)
        }
        let rows = extras ? auxiliary : tasks
        VStack(alignment: .leading, spacing: 12) {
            Picker(tr("사용 내역", "Activity"), selection: $extras) {
                Text(tr("작업", "Tasks") + " \(tasks.count)").tag(false)
                Text(tr("부가 호출", "Auxiliary") + " \(auxiliary.count)").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if rows.isEmpty {
                Text(tr("확인된 내역 없음", "No activity found")).foregroundStyle(Color.quiet)
            } else {
                let missing = rows.filter { $0.usage == nil }.count
                if missing > 0 {
                    Text(tr("사용량 미확인 \(missing)건", "Usage unknown for \(missing)")).foregroundStyle(Color.quiet)
                }
                if extras {
                    Text(tr("연결한 폴더에서 확인된 기록만 표시해요. 캐시 수치는 따로 봐 주세요.",
                            "Only observed folders are included. Cache counts are separate.")).foregroundStyle(Color.quiet)
                }
                ForEach(rows) { job in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Button(job.title) {
                                state.navigate(job.auxiliary == nil ? .all : .terminal)
                                state.selected = job.id
                            }.buttonStyle(.plain).lineLimit(1).font(.headline)
                            Spacer()
                            Text(job.updated, format: .dateTime.month().day().hour().minute())
                        }
                        HStack {
                            Text(job.source)
                            Text(job.model ?? job.assistant.id).lineLimit(1)
                            Spacer()
                            Text(state.projectLabel(job.project)).lineLimit(1)
                        }.foregroundStyle(Color.quiet)
                        if let hook = job.auxiliary {
                            if let parent = state.records.first(where: {
                                $0.project == job.project && $0.assistant == hook.source && $0.thread?.lowercased() == hook.parent
                            }) {
                                Button(tr("원래 작업 · ", "Source · ") + parent.title) {
                                    state.navigate(.all)
                                    state.selected = parent.id
                                }.lineLimit(1)
                            }
                            if hook.count > 0 { Text(tr("응답 \(hook.count)건", "\(hook.count) replies")) }
                        }
                        if let usage = job.usage {
                            HStack {
                                Text(job.external && job.auxiliary == nil ? tr("마지막 응답", "Last reply") : tr("토큰", "Tokens"))
                                Text(tr("입력 ", "In ") + usage.input.formatted())
                                Text(tr("출력 ", "Out ") + usage.output.formatted())
                                if let n = usage.cached { Text(tr("캐시 읽기 ", "Cache read ") + n.formatted()) }
                                if let n = usage.cacheWrite { Text(tr("쓰기 ", "Written ") + n.formatted()) }
                            }.monospacedDigit().font(.callout)
                        } else { Text(tr("사용량 미확인", "Usage unknown")).foregroundStyle(Color.quiet) }
                    }.padding(14).background(Color.brand.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }
}
