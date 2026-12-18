import AppKit
import Observation

extension SubscriptionIssue {
    var label: String {
        switch self {
        case .missing: tr("실행 도구 없음", "Runner missing")
        case .signedOut: tr("로그인 필요", "Sign in required")
        case .alternateBilling: tr("API 키 또는 별도 결제 설정 감지", "API key or alternative billing detected")
        case .unverified: tr("구독 확인 필요", "Subscription not verified")
        case .exhausted: tr("한도 소진", "Quota exhausted")
        }
    }
}

@MainActor @Observable final class Accounts {
    var showing = false
    private(set) var states: [Assistant: Result<String, SubscriptionIssue>] = [:]
    private(set) var limits: [Assistant: [Limit]] = [:]
    private(set) var checking = Set<Assistant>()
    private(set) var authorizing: Assistant?
    private(set) var message: String?
    private var login: Process?
    private var client: RPC?
    private var loginID: String?
    private var cancelled = false

    var busy: Bool { !checking.isEmpty || authorizing != nil }

    // Use the same checks as a real submission. No thread, prompt, or session is created.
    func refresh(folder: URL) async {
        guard !busy else { return }
        message = nil
        states.removeAll()
        async let codex: Void = check(.codex, folder: folder)
        async let claude: Void = check(.claude, folder: folder)
        async let gemini: Void = check(.gemini, folder: folder)
        _ = await (codex, claude, gemini)
    }

    private func check(_ agent: Assistant, folder: URL) async {
        guard checking.insert(agent).inserted else { return }
        defer { checking.remove(agent) }
        limits[agent] = nil
        guard agent.available else { states[agent] = .failure(.missing); return }
        do {
            if agent == .codex {
                let codex = try Codex(folder: folder)
                defer { codex.close() }
                let snapshot = try await codex.inspect()
                limits[agent] = snapshot.limits
                states[agent] = snapshot.subscription
            } else {
                let account = try await Task.detached { try CommandReview.checkAccount(agent, at: folder) }.value
                limits[agent] = account.limits
                states[agent] = .success(account.review.subscription)
            }
        } catch let issue as SubscriptionIssue { states[agent] = .failure(issue) }
        catch { states[agent] = .failure(.unverified) }
    }

    func signIn(_ agent: Assistant, folder: URL, project: URL) async {
        guard !busy, agent.available else { return }
        authorizing = agent
        cancelled = false
        message = nil
        defer { authorizing = nil }
        do {
            try PlanAccess.checkEnvironment(agent)
            // Authenticate outside the selected project's configuration, then check that project again.
            if agent == .codex { try await chatGPT(folder) }
            else if agent == .claude, let url = LocalTool.claude {
                try await authorize(url, ["auth", "login", "--claudeai"], folder)
            } else if agent == .gemini, let url = LocalTool.antigravity {
                try await authorize(url, ["login"], folder)
            } else { throw SubscriptionIssue.missing }
            guard !cancelled else { throw CancellationError() }
        } catch {
            message = cancelled ? tr("로그인 취소됨", "Sign-in cancelled") :
                tr("로그인을 완료하지 못했어요. 현재 연결을 다시 확인했어요.",
                   "Sign-in did not complete. The current connection was checked again.")
        }
        await check(agent, folder: project)
    }

    func cancel() {
        cancelled = true
        if let loginID {
            try? client?.write(["id": "cancel-login", "method": "account/login/cancel", "params": ["loginId": loginID]])
        }
        client?.close()
        if let login, login.isRunning { login.terminate() }
    }

    private func chatGPT(_ folder: URL) async throws {
        let rpc = try RPC(folder: folder)
        client = rpc
        defer { rpc.close(); client = nil; loginID = nil }
        try await rpc.initialize()
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        let start = try await rpc.request("account/login/start", ["type": "chatgpt"])
        guard !cancelled, start.text("type") == "chatgpt", let id = start.text("loginId"), !id.isEmpty,
              let address = start.text("authUrl"), let url = URL(string: address), url.scheme == "https",
              ["auth.openai.com", "chatgpt.com", "auth0.openai.com", "auth.chatgpt.com"].contains(url.host?.lowercased()),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              NSWorkspace.shared.open(url) else { throw DashboardError.connection }
        loginID = id
        rpc.setTimeout(180)
        while !cancelled {
            let event = try await rpc.event()
            let params = event.object("params")
            guard event.text("method") == "account/login/completed", params.text("loginId") == id else { continue }
            guard params["success"] as? Bool == true else { throw DashboardError.connection }
            return
        }
        throw CancellationError()
    }

    // The vendor opens its own browser flow. Never capture sign-in URLs, codes or CLI output.
    private func authorize(_ url: URL, _ args: [String], _ folder: URL) async throws {
        let process = LocalTool.process(url, args, folder: folder)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        login = process
        defer {
            if process.isRunning { process.terminate() }
            login = nil
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(180))
        while process.isRunning {
            guard !cancelled, ContinuousClock.now < deadline else { throw DashboardError.connection }
            try await Task.sleep(for: .milliseconds(200))
        }
        guard process.terminationStatus == 0 else { throw DashboardError.connection }
    }
}
