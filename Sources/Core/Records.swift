import Foundation

enum Assistant: String, Codable, CaseIterable, Identifiable {
    case codex = "Codex", claude = "Claude Code", gemini = "Gemini"
    case muse = "Meta Muse", duet = "Claude Duet", dots = "ChatGPT Dots"
    var id: String { rawValue }
    var browserChat: Bool { self == .muse || self == .dots }
    var personal: Bool { [.muse, .duet, .dots].contains(self) }
}

enum Stage: String, Codable {
    case sending, running, approval, stopping, stopUnconfirmed, stopped, finished, failed, unknown, uncertain
    case prepared, delivered, requested
    var active: Bool { [.sending, .running, .approval, .stopping].contains(self) }
    var needsAttention: Bool { [.requested, .approval, .stopUnconfirmed, .uncertain, .failed, .prepared].contains(self) }
}

struct Usage: Codable, Equatable {
    var input: Int
    var output: Int
    var cached: Int?
    var cacheWrite: Int?
    var thinking: Int?
    var total: Int { input + output }
}

struct Cursor: Codable, Equatable {
    var file: UInt64
    var offset: UInt64 = 0
    var modified: Date
}

struct Job: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var project: String
    var assistant: Assistant
    var stage: Stage
    var updated = Date()
    var model: String?
    var request: String?
    var attachment: String?
    var result: String?
    var usage: Usage?
    var thread: String?
    var turn: String?
    var cursor: Cursor?
    var profile: String?
    var delegation: Delegation?
    var relayRoute: RelayRoute?
    var relayTarget: String?
    var relayAccount: Data?
    var relayApproval: RelayApproval?
    var relayConnect: Bool?
    var step: PlanStep?
    var toolApprovals: Int?
    var toolDeclines: Int?
    var auxiliary: Auxiliary?
    var historyVersion: Int?
    var conversation: String?
    var created: Date?
    var automatic: Bool?
    var choice: ModelChoice?
    var coordination: Coordination?
    var resumed: Bool?
    var stopRequested: Bool?
    var messageDigest: Data?
    var promptOrdinal: Int?
    var precedingTurn: String?
    var canContinue: Bool {
        !external && !assistant.personal && (stage == .finished || (stage == .stopped && stopRequested == true))
    }
    mutating func lostContact() {
        if stage == .stopping { stopRequested = true }
        stage = stopRequested == true ? .stopUnconfirmed : .uncertain
        if webDelivery != nil { webDelivery = .unconfirmed }
    }
    var sessionUsage: Usage?
    var usageScope: UsageScope?
    var webDelivery: WebDelivery?
    var webFingerprint: String?
    var feed: Feed?
    var leadFingerprint: String?
    var reviewThrough: Date?
    var external: Bool { cursor != nil }
    var resumable: Bool { !external && assistant == .codex && (stage.active || stage == .uncertain || stage == .stopUnconfirmed) }
    var displayedStage: Stage {
        external && stage.active && updated.timeIntervalSinceNow < -300 ? .unknown : stage
    }
}

enum DashboardError: Error {
    case storage, connection, changed, blocked, noReply, attachment
}
