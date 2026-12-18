import SwiftUI

struct AccountsView: View {
    let state: Dashboard
    private var accounts: Accounts { state.accounts }
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Assistant?
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(tr("계정 및 구독", "Accounts & subscriptions")).font(.title2.bold())
                Spacer()
                Button(tr("다시 확인", "Check again"), systemImage: "arrow.clockwise") {
                    Task { await refresh() }
                }.disabled(accounts.busy)
            }
            Label(state.projectName + tr(" · 이 Mac의 로그인 사용", " · Using sign-ins on this Mac"), systemImage: "folder")
                .foregroundStyle(Color.quiet).lineLimit(1)
            VStack(spacing: 0) {
                ForEach(PlanAccess.agents) { agent in
                    if agent != .codex { Divider() }
                    row(agent)
                }
            }.padding(.horizontal, 16).background(Color.raised, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line))
            VStack(alignment: .leading, spacing: 7) {
                Label(tr("구독으로만 실행", "Subscription access only"), systemImage: "lock.shield")
                    .font(.headline)
                Text(tr("API 키로 전환하지 않아요. 구독 한도와 초과 사용료 설정은 각 서비스에서 관리해요.",
                        "No API key fallback. Each provider manages plan limits and overage settings."))
                    .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if let agent = accounts.authorizing {
                    Text(agent.id + tr(" · 공식 로그인 화면에서 인증하세요.", " · Finish signing in with the provider."))
                    Spacer()
                    Button(tr("로그인 취소", "Cancel sign-in")) { accounts.cancel() }
                } else {
                    if let message = accounts.message {
                        Text(message).foregroundStyle(Color.warning).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button(tr("닫기", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }.frame(minHeight: 28)
        }.padding(24).frame(width: 580)
            .interactiveDismissDisabled(accounts.authorizing != nil)
            .task { await refresh() }
            .alert(tr("다시 로그인할까요?", "Sign in again?"), isPresented: $confirming, presenting: selection) { agent in
                Button(tr("취소", "Cancel"), role: .cancel) {}
                Button(tr("계속", "Continue")) { start(agent) }
            } message: { agent in
                Text(agent.id + tr("의 공유 로그인이 바뀔 수 있어요. 기존 계정을 계속 쓰려면 취소하세요.",
                                   " may update the shared sign-in. Cancel to keep the current account."))
            }
    }

    private func row(_ agent: Assistant) -> some View {
        let result = accounts.states[agent]
        let waiting = accounts.checking.contains(agent) || accounts.authorizing == agent
        let title = agent == .gemini ? "Gemini · Antigravity" : agent.id
        return HStack(spacing: 13) {
            Image(systemName: agent.symbol).font(.title2).foregroundStyle(Color.brand).frame(width: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                if waiting || result == nil {
                    Text(tr("확인 중", "Checking")).foregroundStyle(Color.quiet)
                } else if case .success(let plan) = result {
                    Label(plan + tr(" · 연결됨", " · Connected"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.quiet)
                    let limits = accounts.limits[agent] ?? []
                    Text(limits.isEmpty ? tr("남은 한도 미제공", "Quota not reported") :
                            tr("남은 한도 · ", "Remaining · ") + limits.map(\.summary).joined(separator: " · "))
                        .font(.callout).monospacedDigit().foregroundStyle(Color.quiet)
                } else if case .failure(let issue) = result {
                    Label(issue.label, systemImage: "exclamationmark.circle").foregroundStyle(Color.warning)
                }
            }
            Spacer()
            if waiting {
                ProgressView().controlSize(.small)
            } else if agent.available {
                let connected = (try? result?.get()) != nil
                Button(connected ? tr("다시 로그인", "Sign in again") : tr("로그인", "Sign in")) {
                    if case .failure(.signedOut) = result { start(agent) }
                    else { selection = agent; confirming = true }
                }.disabled(accounts.busy || result == nil)
                    .accessibilityLabel(title + " " + tr("로그인", "Sign in"))
            }
        }.padding(.vertical, 13)
    }

    private func refresh() async {
        guard let path = state.contextPath else { return }
        await accounts.refresh(folder: URL(fileURLWithPath: path))
        state.updateClaudeQuota(accounts.limits[.claude] ?? [])
    }

    private func start(_ agent: Assistant) {
        guard let path = state.contextPath, let general = state.general else { return }
        Task {
            await accounts.signIn(agent, folder: URL(fileURLWithPath: general), project: URL(fileURLWithPath: path))
            await state.refresh()
        }
    }
}
