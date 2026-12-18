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
                guard let link = try store.briefing().mail, link.enabled else { print("꺼짐"); return }
                print("Duet Gmail · Dots 전달 켜짐")
                if let issue = link.issue { print("보류 사유", issue.rawValue) }
                if let checked = link.checked { print("전용 창 확인", checked.formatted()) }
                if let id = link.lastJobID, let job = try store.job(id) {
                    print("마지막 전달", job.webDelivery?.rawValue ?? job.stage.rawValue)
                }
                return
            }
            guard ["enable", "disable"].contains(action), isatty(STDIN_FILENO) == 1,
                  ProcessInfo.processInfo.environment["DASHBOARD_CHILD"] == nil,
                  NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.king1cell.assistant-dashboard").isEmpty
            else { print("대시보드를 종료하고 터미널에서 enable 또는 disable을 실행하세요."); exit(2) }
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
            print(next == nil ? "전달 꺼짐 · Duet 예약은 별도로 관리하세요." : "연결 저장됨 · 대시보드를 여세요.")
        } catch {
            print("저장된 Dots 연결, 전용 창 제목과 표식을 확인하세요.")
            exit(1)
        }
    }
}
