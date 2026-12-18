import SwiftUI

func tr(_ korean: String, _ english: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("ko") == true ? korean : english
}

extension Stage {
    var label: String {
        switch self {
        case .requested: tr("위임 요청", "Requested")
        case .sending: tr("보내는 중", "Sending")
        case .running: tr("진행 중", "In progress")
        case .approval: tr("승인 대기", "Needs approval")
        case .stopUnconfirmed: tr("중지 미확인", "Stop unconfirmed")
        case .stopping: tr("중지 요청 중", "Stopping")
        case .stopped: tr("중지됨", "Stopped")
        case .finished: tr("완료", "Done")
        case .failed: tr("실패", "Failed")
        case .uncertain: tr("접수 확인 필요", "Check receipt")
        case .unknown: tr("상태 확인 불가", "Status unknown")
        case .prepared: tr("직접 전달 필요", "Ready to copy")
        case .delivered: tr("전달됨", "Sent manually")
        }
    }

    var symbol: String {
        switch self {
        case .finished: "checkmark.circle.fill"
        case .failed, .stopUnconfirmed, .uncertain: "exclamationmark.circle"
        case .unknown: "questionmark.circle"
        case .approval, .requested: "hand.raised"
        case .stopped, .stopping: "stop.circle"
        case .prepared, .delivered: "paperplane"
        default: "clock"
        }
    }

    var tint: Color {
        switch self {
        case .finished: .quiet
        case .failed, .stopUnconfirmed, .uncertain, .approval, .prepared, .requested: .warning
        case .running, .sending, .delivered: .brand
        default: .secondary
        }
    }
}

extension Conversation {
    var title: String {
        if let step = first.step { return step.goal }
        if first.feed != nil { return tr("받은 소식", "Inbox") }
        if let source = first.delegation {
            return source.from.id + tr(" 위임 · ", " handoff · ") + String(source.group.uuidString.prefix(5))
        }
        return first.title
    }
}

extension Job {
    var title: String {
        if let feed { return feed.title }
        if auxiliary != nil { return tr("옵시디언 기록", "Obsidian log") }
        if external { return tr("Claude Code 세션", "Claude Code session") + " · " + String((thread ?? "").prefix(6)) }
        return request?.split(separator: "\n").first.map(String.init) ?? assistant.rawValue
    }

    var source: String {
        if let auxiliary { return auxiliary.source.id + tr(" · 부가 호출", " · Auxiliary") }
        if let coordination { return coordination.role.label + " · " + coordination.reason }
        if let step { return tr("협업 · ", "Team · ") + "\(step.number)/\(step.count)" }
        if let delegation { return delegation.from.id + tr("에서 위임", " handoff") }
        if external { return tr("터미널에서 시작", "From Terminal") }
        if let feed { return feed.assistant.id + " → Dots" }
        if webDelivery != nil { return "Ego Lite" }
        if assistant.personal { return tr("직접 전달", "Manual handoff") }
        return tr("앱에서 시작", "From dashboard")
    }
}

extension Assistant {
    var symbol: String {
        switch self {
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .claude: "sun.max.fill"
        case .gemini: "sparkle"
        case .muse: "infinity"
        case .duet: "bubble.left.and.bubble.right"
        case .dots: "ellipsis"
        }
    }
}

extension Color {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    // Dark mode needs different burgundies for text on black and for fills under white.
    static let brand = adaptive(0x811D3A, 0xEA829C)
    static let brandFill = adaptive(0x811D3A, 0xB62F51)
    static let warning = adaptive(0xAB1635, 0xFF929A)
    static let surface = adaptive(0xFFFFFF, 0x171618)
    static let panel = adaptive(0xF7F6F7, 0x111012)
    static let raised = adaptive(0xFFFFFF, 0x232124)
    static let selectionFill = adaptive(0xEFE3E7, 0x3F222D)
    static let messageFill = adaptive(0xF6F1F3, 0x302329)
    static let line = Color.primary.opacity(0.11)
    static let quiet = Color.primary.opacity(0.68)
}

extension Profile {
    var access: String {
        switch sandbox {
        case "workspaceWrite": tr("프로젝트 편집", "Workspace write")
        case "readOnly": tr("읽기 전용", "Read only")
        case "dangerFullAccess": tr("전체 접근", "Full access")
        default: sandbox
        }
    }
    var approvals: String {
        switch approval {
        case "on-request": tr("요청 시 승인", "On request")
        case "never": tr("승인 요청 없음", "Never ask")
        default: approval
        }
    }
}

extension Coordination.Role {
    var label: String {
        switch self {
        case .lead: tr("메인", "Lead")
        case .helper: tr("위임", "Helper")
        case .review: tr("최종 검토", "Final review")
        }
    }
}
