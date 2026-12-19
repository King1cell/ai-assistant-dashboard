import Foundation

// One pending question per local dot. It is not an executable job until the
// matching user reply has been observed in that same chat.
struct DotRequest: Codable, Equatable {
    let id: UUID
    let created: Date
    let lead: WebDestination
    let target: WebDestination
    let name: String
    let text: String

    var question: String { "\(name)에게 보낼까요?\n\n\(text)" }
    var expired: Bool { Date().timeIntervalSince(created) > 600 }
}

extension Store {
    func queue(_ request: DotRequest, confirmation: DotConfirmation, project: String) throws -> Job {
        let id = request.id.uuidString
        var job = Job(id: id, project: project, assistant: .muse, stage: .requested, request: request.text,
                      delegation: Delegation(from: .dots, group: request.id))
        job.relayTarget = "muse"
        job.webFingerprint = request.target.fingerprint(for: request.text)
        job.leadFingerprint = request.lead.fingerprint(for: id)
        job.relayApproval = .queued
        try transaction {
            let linked = try identities()
            guard try dotRequest() == request, !request.expired, try workspace().includes(project),
                  let dots = linked[Assistant.dots.id], let muse = linked[Assistant.muse.id],
                  request.lead == WebDestination(.dots, identity: dots),
                  request.target == WebDestination(.muse, identity: muse),
                  confirmation.questionTime >= request.created.timeIntervalSince1970.rounded(.down),
                  confirmation.replyTime >= confirmation.questionTime,
                  confirmation.replyTime <= Date().timeIntervalSince1970 + 5,
                  !confirmation.id.isEmpty,
                  try claimNews("dot-confirmation-" + confirmation.id) else { throw DashboardError.changed }
            try reserve(request.id)
            try insert(job)
            try saveDotRequest(nil)
        }
        return job
    }
}
