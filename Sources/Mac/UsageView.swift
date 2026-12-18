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
        default: tr("Claude Code · 마지막 응답 사용량만 표시", "Claude Code · Latest reply tokens only")
        }
    }
}
