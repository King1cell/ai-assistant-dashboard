import AppKit

// Local setup only. This does not talk to Gmail, touch Accessibility, or create a Duet routine.
@main enum DuetMailSetup {
    static func main() {
        do {
            let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                .appendingPathComponent("DashboardData")
            guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("dashboard.sqlite").path)
            else { throw DashboardError.storage }
            let store = try Store(directory: folder)
            let action = CommandLine.arguments.dropFirst().first ?? "status"
            if action == "status" {
                let settings = try store.briefing()
                if let review = settings.review {
                    let formatter = ISO8601DateFormatter()
                    formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
                    print("하루 복기 · 다음 예정", formatter.string(from: review.next))
                    if let id = review.lastJobID, let job = try store.job(id) {
                        print("마지막 복기", job.webDelivery?.rawValue ?? job.stage.rawValue)
                    }
                }
                guard let link = settings.mail, link.enabled else { print("Duet Gmail 꺼짐"); return }
                print("Duet Gmail · Dots 전달 켜짐")
                if let issue = link.issue { print("보류 사유", issue.rawValue) }
                if let checked = link.checked { print("전용 창 확인", checked.formatted()) }
                if let id = link.lastJobID, let job = try store.job(id) {
                    print("마지막 전달", job.webDelivery?.rawValue ?? job.stage.rawValue)
                }
                return
            }
            guard ["enable", "disable", "review-enable", "review-disable"].contains(action), isatty(STDIN_FILENO) == 1,
                  ProcessInfo.processInfo.environment["DASHBOARD_CHILD"] == nil,
                  NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.king1cell.assistant-dashboard").isEmpty
            else { print("Moa를 종료하고 터미널에서 설정 명령을 실행하세요."); exit(2) }
            if action.hasPrefix("review-") {
                let enabled = action == "review-enable"
                try store.transaction {
                    var settings = try store.briefing()
                    if enabled {
                        guard let lead = try store.identities()[Assistant.dots.id],
                              let recipient = WebDestination(.dots, identity: lead), recipient.profile != nil
                        else { throw DashboardError.blocked }
                        if settings.review?.recipient != recipient {
                            settings.review = DailyReview(recipient: recipient, next: DailyReview.nextEvening(after: Date()))
                        }
                    } else { settings.review = nil }
                    try store.saveBriefing(settings)
                }
                print(enabled ? "하루 복기 켜짐 · 매일 한국 시간 21시" : "하루 복기 꺼짐")
                return
            }
            let current = try store.briefing().mail
            var next = current
            if action == "enable" {
                guard let identity = try store.identities()[Assistant.dots.id],
                      let recipient = WebDestination(.dots, identity: identity) else { throw DashboardError.blocked }
                print("Duet 전용 창 제목과 보고서의 영문·숫자 표식을 한 줄씩 입력하세요.")
                guard let channel = readLine(), (1...128).contains(channel.count),
                      let tag = readLine(), tag.wholeMatch(of: #/[A-Za-z0-9]{6,32}/#) != nil else { throw DashboardError.blocked }
                print("현재 Dots 대화로 이 창의 메일 요약을 전달합니다. 동의하면 연결을 입력하세요.")
                guard readLine() == "연결" else { return }
                next = DuetMailLink(channel: channel, tag: tag, recipient: recipient, enabled: true)
            } else {
                next = nil
            }
            try store.transaction {
                var settings = try store.briefing()
                guard settings.mail == current else { throw DashboardError.changed }
                settings.mail = next
                try store.saveBriefing(settings)
            }
            print(next == nil ? "전달 꺼짐 · Duet 예약은 별도로 관리하세요." : "연결 저장됨 · Moa를 여세요.")
        } catch {
            print("저장된 Dots 연결, 전용 창 제목과 표식을 확인하세요.")
            exit(1)
        }
    }
}
