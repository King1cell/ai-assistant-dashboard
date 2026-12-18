import SwiftUI

struct Tour: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state = Dashboard(sample: true)
    @State private var dark = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(tr("둘러보기", "Preview"), systemImage: "eye").font(.headline)
                Text(tr("예시 데이터 · 전송 없음", "Sample data · No delivery")).foregroundStyle(Color.quiet)
                Spacer()
                Button { dark.toggle() } label: {
                    Image(systemName: dark ? "sun.max" : "moon")
                }.accessibilityLabel(tr("테마 전환", "Toggle appearance"))
                Button(tr("닫기", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(14)
            Divider()
            WorkspaceView(state: state)
        }.frame(width: 1010, height: 673).tint(.brand)
            .preferredColorScheme(dark ? .dark : .light)
    }
}

struct WorkspaceView: View {
    let state: Dashboard
    var body: some View {
        HStack(spacing: 0) {
            Sidebar(state: state).frame(width: 230)
            Divider()
            if state.screen == .chat {
                ChatView(state: state)
                if state.showInspector {
                    Divider()
                    ChatInspector(state: state).frame(width: 266)
                }
            } else if state.screen == .usage {
                UsageView(state: state)
            } else {
                Inbox(state: state).frame(minWidth: 287, idealWidth: 328, maxWidth: 365)
                Divider()
                if let job = state.current {
                    JobDetail(state: state, job: job).id(job.id)
                } else { EmptyDetail(state: state) }
            }
        }.background(Color.surface)
    }
}
