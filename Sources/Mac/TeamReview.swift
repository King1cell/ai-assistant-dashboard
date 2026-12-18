import Foundation
import Observation

// A prepared Codex session belongs to one review. Closing the sheet discards unused sessions.
@MainActor enum ReviewedAgent {
    case codex(Codex, Profile)
    case command(CommandReview)

    var label: String {
        switch self {
        case .codex(_, let profile): return profile.summary
        case .command(let review): return [review.subscription, review.model, review.effort].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    var commandWildcard: Bool {
        if case .command(let review) = self { return review.commandWildcard }
        return false
    }

    func close() {
        if case .codex(let client, _) = self { client.close() }
    }
}

@Observable @MainActor final class TeamReview {
    let rows: [Job]
    private(set) var prepared: [String: ReviewedAgent] = [:]
    private(set) var reasons: [String: String] = [:]
    private(set) var checking = true
    private var closed = false
    private var started = false

    init(rows: [Job]) { self.rows = rows }

    func prepare(in app: Dashboard) async {
        guard !started, !closed else { return }
        started = true
        defer { checking = false }
        for job in rows where job.stage == .requested {
            guard !closed, !Task.isCancelled, app.records.contains(job), app.readable(job.project) else { break }
            if let reason = app.exclusion(job.assistant) {
                reasons[job.id] = reason
                continue
            }
            let needed = job.step?.after ?? []
            let eligible = needed.allSatisfy { n in
                guard let source = rows.first(where: { $0.step?.number == n }) else { return false }
                return prepared[source.id] != nil || (source.stage == .finished && source.result?.isEmpty == false &&
                                                       (source.toolDeclines ?? 0) == 0)
            }
            if job.inputs(in: rows) != nil && job.proposalText(in: rows) == nil {
                reasons[job.id] = tr("전달할 답변이 64KB를 넘어요.", "Linked answers exceed 64 KB.")
                continue
            }
            guard eligible else {
                reasons[job.id] = tr("이전 결과 확인 필요", "Check earlier results")
                continue
            }
            let folder = URL(fileURLWithPath: job.project)
            do {
                let engine: ReviewedAgent
                if job.assistant == .codex {
                    let client = try Codex(folder: folder)
                    do {
                        guard let profile = try await client.prepare().profile else { throw DashboardError.changed }
                        engine = .codex(client, profile)
                    } catch { client.close(); throw error }
                } else {
                    let review = try await Task.detached { try CommandReview.inspect(job.assistant, at: folder) }.value
                    engine = .command(review)
                }
                guard !closed, !Task.isCancelled else { engine.close(); return }
                prepared[job.id] = engine
            } catch let issue as SubscriptionIssue { reasons[job.id] = issue.label }
            catch { reasons[job.id] = tr("연결·설정 확인 필요", "Check connection and settings") }
        }
    }

    func take() -> [String: ReviewedAgent] {
        guard !checking, !closed else { return [:] }
        closed = true
        defer { prepared.removeAll() }
        return prepared
    }

    func discard() {
        closed = true
        for agent in prepared.values { agent.close() }
        prepared.removeAll()
    }
}
