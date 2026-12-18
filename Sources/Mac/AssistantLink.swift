import SwiftUI

struct AssistantLink: View {
    let identity: Identity
    let assistant: Assistant
    @State private var failed = false
    @State private var opening = false

    static var failure: String {
        tr("주소와 에고라이트 프로필을 확인하세요. 다른 계정으로 열지 않았어요.",
           "Check the address and Ego Lite profile. No other account was opened.")
    }

    static var duetFailure: String {
        tr("Duet 앱을 열 수 없어요. 설치 상태를 확인해 주세요.",
           "Could not open Claude Duet. Check the installed app.")
    }

    var body: some View {
        if assistant == .duet, let duet = DuetApp.installed() {
            Button {
                opening = true
                Task {
                    failed = !(await duet.open())
                    opening = false
                }
            } label: {
                Label(tr("Duet 앱 열기", "Open Duet app"), systemImage: "macwindow")
            }.disabled(opening)
                .alert(Self.duetFailure, isPresented: $failed) { Button(tr("확인", "OK")) {} }
        } else if let url = identity.destination(for: assistant) {
            Button {
                opening = true
                Task {
                    failed = !(await Self.open(url, profile: identity.browserProfile))
                    opening = false
                }
            } label: {
                Label(tr("기존 비서 열기", "Open assistant"), systemImage: "arrow.up.right.square")
            }.disabled(opening)
                .alert(Self.failure, isPresented: $failed) { Button(tr("확인", "OK")) {} }
        }
    }

    @MainActor static func open(_ url: URL, profile: String?) async -> Bool {
        guard let profile else { return NSWorkspace.shared.open(url) }
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        return await Task.detached(priority: .userInitiated) {
            (try? EgoSession.open(url, profile: profile, folder: folder)) == true
        }.value
    }
}
