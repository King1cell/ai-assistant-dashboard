import SwiftUI

struct ChatView: View {
    @Bindable var state: Dashboard

    var body: some View {
        let chat = state.chat
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(state.workspace.projects) { project in
                        Button(state.projectLabel(project.path)) { state.openChat(project.path) }
                    }
                } label: {
                    let name = state.projectName
                    Label(name.count > 14 ? String(name.prefix(12)) + "…" : name,
                          systemImage: state.draftPath == state.general ? "tray" : "folder")
                }.menuStyle(.borderlessButton).fixedSize().help(state.draftPath ?? "")
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                Text(chat?.title ?? tr("새 대화", "New chat")).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                Button { state.showInspector.toggle() } label: {
                    Image(systemName: "sidebar.right").font(.system(size: 16))
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(state.showInspector ? Color.primary : Color.quiet)
                    .help(tr("진행 상황과 사용량", "Progress and usage"))
                    .accessibilityLabel(tr("진행 상황과 사용량", "Progress and usage"))
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }.padding(.horizontal, 20).frame(height: 55)
            Divider()
            if let chat {
                if let group = chat.first.step?.group {
                    TeamOverview(state: state, group: group).id(group)
                }
                transcript(chat).id(chat.id)
            } else {
                welcome
            }
            ChatInput(state: state)
                .frame(maxWidth: 825).padding(.horizontal, 24).padding(.bottom, 19).padding(.top, 10)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var welcome: some View {
        VStack(spacing: 17) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 68, height: 68).accessibilityHidden(true)
            Text(state.storageReady || state.sample ? tr("Moa가 무엇을 도와드릴까요?", "How can Moa help?") :
                    tr("대화 불러오는 중", "Loading chats")).font(.system(size: 25, weight: .semibold))
            HStack(spacing: 9) {
                starter("magnifyingglass", tr("자료 조사", "Research"), tr("관련 자료를 조사해 줘. 주제는 ", "Find sources about "))
                starter("doc.text", tr("문서 요약", "Summarize"), tr("이 문서를 세 줄로 요약해 줘.", "Summarize this document in three lines."))
                starter("chevron.left.forwardslash.chevron.right", tr("코드 구현", "Write code"), tr("다음 기능을 구현해 줘. ", "Implement this feature. "))
            }.buttonStyle(.plain).disabled(!state.draft.request.isEmpty || state.sample)
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func starter(_ icon: String, _ label: String, _ prompt: String) -> some View {
        Button {
            state.draft.request = prompt
            state.focusRequest += 1
        } label: {
            Label(label, systemImage: icon).padding(.horizontal, 13).padding(.vertical, 9)
                .overlay(Capsule().stroke(Color.line)).contentShape(Capsule())
        }
    }

    private func transcript(_ chat: Conversation) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    ForEach(chat.turns) { job in
                        MessageView(state: state, job: job).id(job.id)
                    }
                    Color.clear.frame(height: 1).id("end")
                }.frame(maxWidth: 777, alignment: .leading).padding(.horizontal, 26).padding(.top, 26)
                    .frame(maxWidth: .infinity)
            }
            .onAppear {
                if let id = state.selected, id != chat.last.id { reader.scrollTo(id, anchor: .top) }
                else { reader.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: chat.last.id) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.last.stage) { _, stage in
                if stage == .approval || stage == .finished { reader.scrollTo(chat.last.id, anchor: .top) }
            }
            .onChange(of: state.selected) { _, id in
                if let id { reader.scrollTo(id, anchor: .top) }
            }
            .onChange(of: state.scrollRequest) { _, _ in
                if let id = state.selected { reader.scrollTo(id, anchor: .top) }
            }
        }
    }
}

private struct MessageView: View {
    let state: Dashboard
    let job: Job
    @State private var viewingPosts = false

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack {
                let delegated = job.coordination.map { $0.role != .lead } ?? false
                if !delegated { Spacer(minLength: 38) }
                VStack(alignment: delegated ? .leading : .trailing, spacing: 8) {
                    if let part = job.coordination, part.role == .helper {
                        Text(state.name(part.leader) + tr("의 요청", " assigned this"))
                            .font(.caption).foregroundStyle(Color.quiet)
                    }
                    if let feed = job.feed {
                        Label(state.name(feed.assistant) + " · " + feed.title, systemImage: "tray.and.arrow.down")
                            .foregroundStyle(Color.brand).font(.headline)
                    }
                    if let attachment = job.attachment {
                        Label(attachment, systemImage: "paperclip").foregroundStyle(Color.quiet).lineLimit(1)
                    }
                    Text(job.request ?? job.title).font(.system(size: 15)).lineSpacing(4).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(.horizontal, 17).padding(.vertical, 12)
                    .background(delegated ? Color.raised : Color.messageFill, in: RoundedRectangle(cornerRadius: 18))
                if delegated { Spacer(minLength: 38) }
            }
            if job.feed?.assistant == .muse || job.assistant == .muse {
                let posts = SocialPost.collect([job.request ?? ""])
                if !posts.isEmpty {
                    Button {
                        viewingPosts = true
                    } label: {
                        Label(tr("게시물 보기", "View posts") + " · \(posts.count)", systemImage: "photo.on.rectangle")
                    }
                    .sheet(isPresented: $viewingPosts) { SharedPosts(state: state, selection: posts) }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    Avatar(assistant: job.assistant, picture: state.identity(job.assistant).avatar,
                           pose: job.stage.active ? .working : .idle, animate: job.stage.active || state.chat?.last.id == job.id)
                        .scaleEffect(0.8).frame(width: 29, height: 29)
                    Text(state.name(job.assistant)).font(.headline).lineLimit(1)
                    if let role = job.coordination?.role {
                        Text(role.label).font(.caption).foregroundStyle(Color.brand)
                    } else if job.automatic == true {
                        Text(tr("자동", "Auto")).font(.caption).foregroundStyle(Color.brand)
                            .padding(.horizontal, 6).padding(.vertical, 3).background(Color.brand.opacity(0.08), in: Capsule())
                    }
                    Text(job.started, style: .time).font(.caption).foregroundStyle(Color.quiet)
                    Spacer(minLength: 0)
                    if job.stage != .finished && state.active != job.id { Status(stage: job.stage) }
                }
                JobActions(state: state, job: job)
                if let response = job.result, !response.isEmpty {
                    Answer(text: response).equatable()
                }
                HStack(spacing: 14) {
                    if let response = job.result {
                        CopyButton(response).labelStyle(.iconOnly).help(tr("답변 복사", "Copy response"))
                    }
                    Button {
                        state.navigate(.all)
                        state.selected = job.id
                    } label: {
                        Image(systemName: "info.circle")
                    }.help(tr("작업 상세", "Task details")).accessibilityLabel(tr("작업 상세", "Task details"))
                    if let model = job.model { Text(model).font(.caption).lineLimit(1) }
                }.buttonStyle(.plain).foregroundStyle(Color.quiet)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
