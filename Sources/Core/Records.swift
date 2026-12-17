import Foundation

enum Assistant: String, Codable, CaseIterable, Identifiable {
    case codex = "Codex", claude = "Claude Code", gemini = "Gemini"
    case muse = "Meta Muse", duet = "Claude Duet", dots = "ChatGPT Dots"
    var id: String { rawValue }
    var manual: Bool { [.muse, .duet, .dots].contains(self) }
}

enum Stage: String, Codable {
    case sending, running, approval, stopping, stopped, finished, failed, unknown, uncertain
    case prepared, delivered
    var active: Bool { [.sending, .running, .approval, .stopping].contains(self) }
    var needsAttention: Bool { [.approval, .uncertain, .failed, .prepared].contains(self) }
}

struct Usage: Codable, Equatable {
    var input: Int
    var output: Int
    var cached: Int?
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
    var external: Bool { cursor != nil }
    var resumable: Bool { !external && assistant == .codex && (stage.active || stage == .uncertain) }
    var displayedStage: Stage {
        external && stage.active && updated.timeIntervalSinceNow < -300 ? .unknown : stage
    }
}

struct Workspace: Codable {
    var folder: String?
    var observing = false
    var since = Date.distantPast
    var lookups = 0
    var submissions = 0
}

enum DashboardError: Error {
    case storage, connection, changed, blocked, noReply, attachment
}
