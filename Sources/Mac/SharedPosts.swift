import SwiftUI
import WebKit

struct SharedPosts: View {
    let state: Dashboard
    var selection: [SocialPost]?
    @Environment(\.dismiss) private var dismiss
    @State private var posts = [SocialPost]()
    @State private var index = 0
    @State private var loading = true
    @State private var missing = false
    @State private var refresh = 0
    @State private var session = WKWebsiteDataStore.nonPersistent()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label(tr("공유 게시물", "Shared posts"), systemImage: "photo.stack")
                    .font(.headline)
                if posts.indices.contains(index) {
                    let post = posts[index]
                    Text(post.instagram ? (post.reel ? tr("릴스", "Reel") : "Instagram") : "Threads")
                        .foregroundStyle(Color.quiet)
                }
                Spacer()
                if posts.count > 1 {
                    Button { index -= 1 } label: { Image(systemName: "chevron.left") }
                        .disabled(index == 0).accessibilityLabel(tr("이전 게시물", "Previous post"))
                    Text("\(index + 1) / \(posts.count)").monospacedDigit()
                    Button { index += 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(index + 1 >= posts.count).accessibilityLabel(tr("다음 게시물", "Next post"))
                }
                Button(tr("닫기", "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(16)
            Divider()
            Group {
                if loading {
                    ProgressView(tr("공유한 게시물 찾는 중", "Finding shared posts"))
                } else if posts.indices.contains(index) {
                    PostViewer(state: state, post: posts[index], session: session).id(posts[index].id)
                } else {
                    ContentUnavailableView(missing ? tr("연결을 확인하세요", "Check your connection") :
                        tr("공유한 게시물이 없어요", "No shared posts"), systemImage: "photo.on.rectangle")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if missing {
                Divider()
                HStack {
                    Text(tr("일부 대화를 읽지 못했어요.", "Some chats were unavailable."))
                    Spacer()
                    Button(tr("다시 확인", "Check again")) { refresh += 1 }
                }.padding(12)
            }
        }
        .frame(width: 550, height: min(720, (NSScreen.main?.visibleFrame.height ?? 820) - 110))
        .task(id: refresh) {
            loading = true
            defer { loading = false }
            if let selection { posts = selection; return }
            guard let folder = state.general else { missing = true; return }
            var links = [String]()
            missing = false
            for feed in [Feed.instagram, .muse] {
                let center = state.briefings
                guard let subscription = center.settings.feeds[feed.id] else { continue }
                guard center.matches(feed, in: state) else { missing = true; continue }
                let receipt = await EgoSession.converse(subscription.source, source: "shared." + feed.id,
                                                        folder: URL(fileURLWithPath: folder))
                guard !Task.isCancelled else { return }
                guard center.matches(feed, in: state), receipt.status == .read, let found = receipt.posts
                else { missing = true; continue }
                links.append(contentsOf: found)
            }
            index = 0
            posts = SocialPost.collect(links)
        }
    }
}

private struct PostViewer: View {
    let state: Dashboard
    let post: SocialPost
    let session: WKWebsiteDataStore
    @State private var failed = false
    @State private var loading = true
    @State private var attempt = 0
    @State private var opening = false
    @State private var openFailed = false
    @State private var playback = 0
    @State private var noVideo = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if failed {
                    Button(tr("다시 불러오기", "Reload")) {
                        failed = false
                        loading = true
                        attempt += 1
                    }
                } else {
                    GeometryReader { frame in
                        let ratio = post.reel ? 0.49 : 0.74
                        let width = max(280, min(frame.size.width, frame.size.height * ratio))
                        PostPage(post: post, session: session, loading: $loading, failed: $failed,
                                 noVideo: $noVideo, playback: playback)
                            .id(attempt)
                            .frame(width: width)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if loading { ProgressView().controlSize(.small) }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                if !failed {
                    Button {
                        noVideo = false
                        playback += 1
                    } label: {
                        Label(tr("재생 / 일시 정지", "Play / Pause"), systemImage: "playpause")
                    }.disabled(loading)
                }
                Text(failed ? tr("게시물을 열지 못했어요.", "Post unavailable.") :
                    noVideo ? tr("재생할 영상이 없어요.", "No video in view.") :
                    tr("로그인 필요 시 원본 열기", "Open original for sign-in"))
                    .font(.callout).foregroundStyle(Color.quiet)
                Spacer()
                Button {
                    opening = true
                    Task {
                        openFailed = !(await AssistantLink.open(post.url, profile: state.identity(.muse).browserProfile))
                        opening = false
                    }
                } label: {
                    Label(tr("원본 열기", "Open original"), systemImage: "arrow.up.right.square")
                }.disabled(opening).alert(AssistantLink.failure, isPresented: $openFailed) {
                    Button(tr("확인", "OK")) {}
                }
            }.padding(14)
        }
    }
}

// Show one first-party post on demand. Never move a browser cookie or cache the user's media.
private struct PostPage: NSViewRepresentable {
    let post: SocialPost
    let session: WKWebsiteDataStore
    @Binding var loading: Bool
    @Binding var failed: Bool
    @Binding var noVideo: Bool
    let playback: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = session
        config.mediaTypesRequiringUserActionForPlayback = .all
        let web = WKWebView(frame: .zero, configuration: config)
        web.pageZoom = post.reel ? 0.81 : 0.9
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: post.url))
        return web
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.playback != playback else { return }
        context.coordinator.playback = playback
        // Control only the video visible in the post. Leave sign-in dialogs and site controls intact.
        view.callAsyncJavaScript("""
            for (const video of document.querySelectorAll('video')) {
                const r = video.getBoundingClientRect()
                const x = (r.left + r.right) / 2, y = (r.top + r.bottom) / 2
                if (r.width < 120 || x < 0 || y < 0 || x >= innerWidth || y >= innerHeight) continue
                if (document.elementFromPoint(x, y)?.closest('[role=dialog]')) continue
                if (video.paused) await video.play()
                else video.pause()
                return true
            }
            return false
            """, arguments: [:], in: nil, in: .defaultClient) { result in
                noVideo = (try? result.get() as? Bool) != true
            }
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        web.navigationDelegate = nil
        web.stopLoading()
        web.pauseAllMediaPlayback()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: PostPage
        var playback: Int
        init(_ parent: PostPage) { self.parent = parent; playback = parent.playback }

        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, url.scheme == "https", url.host == parent.post.url.host,
                  url.user == nil, url.password == nil, url.port == nil, action.targetFrame != nil else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) { parent.loading = false }
        func webView(_ web: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
        func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) { parent.failed = true }
        private func fail(_ error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { parent.failed = true }
        }
    }
}
