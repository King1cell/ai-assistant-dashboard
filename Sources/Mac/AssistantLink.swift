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

    var body: some View {
        if let url = identity.destination(for: assistant) {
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
            (try? EgoSession.openMuse(url, profile: profile, folder: folder)) == true
        }.value
    }
}
