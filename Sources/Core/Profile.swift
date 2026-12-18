import Foundation

struct RemoteProfile: Decodable {
    let name: String
    let instructions: String
    let digest: String
    let video: Bool

    func merged(into current: Identity, for assistant: Assistant, expected: Identity,
                thumbnail: Data?) throws -> Identity {
        guard assistant.browserChat, current == expected, current.syncProfile == true,
              WebDestination(assistant, identity: current) != nil,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 48, instructions.utf8.count <= 32768,
              thumbnail != nil || (digest == current.profileDigest && current.avatar != nil)
        else { throw DashboardError.changed }
        var result = current
        result.name = name
        result.instructions = instructions
        result.avatar = thumbnail ?? current.avatar
        result.profileDigest = digest
        return result
    }
}

enum AvatarPose {
    case idle, working, waiting, waving

    var row: Int {
        switch self {
        case .idle: 0
        case .working: 7
        case .waiting: 6
        case .waving: 3
        }
    }

    var milliseconds: [Int] {
        switch self {
        case .idle: [280, 110, 110, 140, 140, 320]
        case .working: [120, 120, 120, 120, 120, 220]
        case .waiting: [150, 150, 150, 150, 150, 260]
        case .waving: [140, 140, 140, 280]
        }
    }

    static func frame(at millis: Int, durations: [Int]) -> Int {
        let length = durations.reduce(0, +)
        guard length > 0 else { return 0 }
        var elapsed = millis % length
        for (i, delay) in durations.enumerated() {
            if elapsed < delay { return i }
            elapsed -= delay
        }
        return 0
    }
}
