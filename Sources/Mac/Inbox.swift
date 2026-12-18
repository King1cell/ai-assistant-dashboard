import SwiftUI

struct Sidebar: View {
    @Bindable var state: Dashboard
    @State private var tour = false
    @FocusState private var searching: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { state.compose() } label: {
                    HStack {
                        Label(tr("새 대화", "New chat"), systemImage: "square.and.pencil").fontWeight(.semibold)
                        Spacer()
                        Text("⌘N").font(.caption).foregroundStyle(.white.opacity(0.88))
                    }.frame(height: 35).padding(.horizontal, 11)
                        .foregroundStyle(.white)
                        .background(Color.brandFill, in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!state.canStartChat)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                TextField(tr("대화 검색", "Search chats"), text: $state.chatSearch)
                    .textFieldStyle(.plain).focused($searching)
                if !state.chatSearch.isEmpty {
                    Button { state.chatSearch = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(tr("검색 지우기", "Clear search"))
                }
            }.foregroundStyle(Color.quiet).padding(.horizontal, 10).frame(height: 32)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(searching ? Color.brand : .clear))
                .background {
                    if state.screen == .chat {
                        Button("") { searching = true }.keyboardShortcut("f").hidden()
                    }
                }
            if !state.sample {
                Button { state.briefings.showing = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tray.full").foregroundStyle(Color.brand)
                        Text(state.name(.dots) + tr(" 소식", " inbox")).lineLimit(1)
                        Spacer(minLength: 0)
                        if state.briefings.running {
                            ProgressView().controlSize(.mini)
                        } else if !state.briefings.issues.isEmpty {
                            Image(systemName: "exclamationmark.circle").foregroundStyle(Color.warning)
                        } else {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
                        }
                    }.frame(height: 28).padding(.horizontal, 10).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!state.storageReady)
            }
            if state.screen != .chat {
                Button { state.navigate(.chat) } label: {
                    Label(tr("대화로 돌아가기", "Back to chat"), systemImage: "arrow.left")
                }.buttonStyle(.borderless).padding(.leading, 8)
            }
            ScrollView {
                ProjectList(state: state)
            }.frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 4) {
                nav(.all, "tray")
                nav(.attention, "bell", count: state.records.filter { $0.displayedStage.needsAttention }.count)
                nav(.terminal, "terminal")
                nav(.usage, "gauge.with.dots.needle.33percent")
            }
            AgentGrid(state: state)
            if !state.sample {
                Divider()
                Button { state.accounts.showing = true } label: {
                    Label(tr("계정 및 구독", "Accounts & subscriptions"), systemImage: "person.crop.circle")
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 8).disabled(!state.canCompose || state.checking)
                    .help(tr("계정 및 구독 ⌘,", "Accounts & subscriptions ⌘,"))
                HStack {
                    Button { state.managing = true } label: {
                        Label(tr("프로젝트 관리", "Manage projects"), systemImage: "slider.horizontal.3")
                    }.disabled(!state.storageReady)
                    Spacer()
                    Button { tour = true } label: {
                        Image(systemName: "questionmark.circle").frame(width: 24, height: 24)
                    }.help(tr("둘러보기", "Preview")).accessibilityLabel(tr("둘러보기", "Preview"))
                }.foregroundStyle(Color.quiet).buttonStyle(.plain).padding(.horizontal, 8)
            }
        }.padding(.horizontal, 13).padding(.top, 14).padding(.bottom, 14)
            .background(Color.panel)
            .sheet(isPresented: $tour) { Tour() }
    }

    private func nav(_ page: Screen, _ icon: String, count: Int = 0) -> some View {
        let selected = state.screen == page
        return Button { state.navigate(page) } label: {
            Image(systemName: icon).font(.system(size: 15)).frame(maxWidth: .infinity).frame(height: 30)
                .foregroundStyle(selected ? Color.brand : Color.quiet)
                .background(selected ? Color.selectionFill : .clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 4).background(Color.brandFill, in: Capsule())
                    }
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(page.title).accessibilityLabel(page.title)
            .accessibilityValue(count > 0 ? "\(count)" : "").accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension Dashboard {
    var observingActivity: Bool {
        workspace.projects.contains { $0.observing && (activityProject == nil || $0.path == activityProject) }
    }
}

struct Inbox: View {
    @Bindable var state: Dashboard
    @FocusState private var focused: Bool
    private var pageTitle: String {
        if case .assistant(let agent) = state.screen { return state.name(agent) }
        return state.screen.title
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(pageTitle)
                    .font(.system(size: 21, weight: .bold)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { state.compose() } label: {
                    Label(tr("새 대화", "New chat"), systemImage: "plus")
                }.buttonStyle(.borderedProminent).disabled(!state.canStartChat)
            }.padding(.horizontal, 18)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
                TextField(tr("작업 검색", "Search tasks"), text: $state.search)
                    .textFieldStyle(.plain).focused($focused)
                if !state.search.isEmpty {
                    Button { state.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(tr("검색 지우기", "Clear search"))
                }
            }.padding(9).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(focused ? Color.brand : .clear))
                .padding(.horizontal, 16)
                .background(Button("") { focused = true }.keyboardShortcut("f").hidden())
            Picker(tr("프로젝트", "Project"), selection: $state.activityProject) {
                Text(tr("모든 프로젝트", "All projects")).tag(String?.none)
                ForEach(state.workspace.projects) { project in
                    Text(state.projectLabel(project.path)).tag(Optional(project.path))
                }
            }.labelsHidden().padding(.horizontal, 16).onChange(of: state.activityProject) { _, _ in state.selected = nil }
            if state.historyError || (state.screen == .terminal && !state.observingActivity) {
                Label(state.historyError ? tr("일부 기록 확인 불가", "Some history unavailable")
                      : tr("관찰 꺼짐", "Observation off"), systemImage: "eye.slash")
                    .font(.callout).foregroundStyle(Color.quiet).padding(.horizontal, 18)
            }
            let items = state.filtered
            let pickedID = items.contains { $0.id == state.selected } ? state.selected : items.first?.id
            if items.isEmpty {
                Text(state.search.isEmpty ? tr("작업 없음", "No tasks") : tr("검색 결과 없음", "No results"))
                    .foregroundStyle(Color.quiet).frame(maxWidth: .infinity).padding(.top, 36)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(items) { job in
                            let picked = job.id == pickedID
                            Button { state.selected = job.id } label: {
                                VStack(alignment: .leading, spacing: 9) {
                                    HStack(spacing: 6) {
                                        Image(systemName: job.assistant.symbol).foregroundStyle(picked ? Color.brand : Color.primary)
                                            .accessibilityHidden(true)
                                        Text(state.name(job.assistant)).fontWeight(.medium)
                                        Spacer()
                                        Text(job.updated, format: .dateTime.month().day().hour().minute())
                                            .foregroundStyle(Color.quiet).monospacedDigit()
                                    }.font(.system(size: 12))
                                    Text(job.title).font(.system(size: 15, weight: .semibold))
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                    HStack {
                                        Status(stage: job.displayedStage)
                                        Spacer()
                                        if job.attachment != nil { Image(systemName: "paperclip") }
                                        if state.activityProject == nil {
                                            Text(state.projectLabel(job.project)).lineLimit(1).truncationMode(.middle)
                                                .font(.system(size: 12)).help(job.project)
                                        } else { Text(job.source).font(.system(size: 12)) }
                                    }.foregroundStyle(Color.quiet)
                                }.padding(13).contentShape(Rectangle())
                                    .background(picked ? Color.selectionFill : .clear,
                                                in: RoundedRectangle(cornerRadius: 11))
                                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(picked ? Color.brand.opacity(0.26) : .clear))
                            }.buttonStyle(.plain).accessibilityAddTraits(picked ? .isSelected : [])
                        }
                    }.padding(.horizontal, 10)
                }
            }
            HStack {
                if state.checking || state.scanning {
                    ProgressView().controlSize(.small)
                } else { Image(systemName: "clock.arrow.circlepath") }
                if let checked = (state.inspection ?? state.lastCheck)?.checked {
                    Text(checked, style: .time).monospacedDigit()
                    Text(tr("확인", "checked"))
                }
                Spacer()
                Button { Task { await state.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }.disabled(state.checking || state.sample).accessibilityLabel(tr("새로고침", "Refresh"))
            }.font(.system(size: 12)).foregroundStyle(Color.quiet).padding(.horizontal, 18).padding(.bottom, 14)
        }.padding(.top, 21)
    }
}

struct EmptyDetail: View {
    let state: Dashboard
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 32, weight: .light)).foregroundStyle(Color.brand)
                .frame(width: 72, height: 72).background(Color.brand.opacity(0.09), in: Circle())
            Text(title).font(.system(size: 21, weight: .semibold))
            Text(description).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                .lineSpacing(4).frame(maxWidth: 350)
            if !state.sample && state.storageReady && state.search.isEmpty && state.screen != .attention {
                if observeOnly {
                    Button(tr("연결 관리", "Connections")) { state.managing = true }
                } else {
                    HStack {
                        Button(tr("새 대화", "New chat")) { state.compose() }
                            .disabled(!state.canStartChat).buttonStyle(.borderedProminent)
                        if state.availableProjects.isEmpty && FileManager.default.isReadableFile(atPath: state.example.path) {
                            Button(tr("예시 프로젝트", "Sample project")) { state.connect([state.example]) }
                        }
                    }.controlSize(.large)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    var observeOnly: Bool { state.screen == .terminal }
    var icon: String { observeOnly ? "terminal" : "tray" }
    var title: String {
        if !state.sample && !state.storageReady { return tr("저장소 연결 중", "Connecting storage") }
        if !state.search.isEmpty { return tr("검색 결과 없음", "No matches") }
        if state.screen == .attention { return tr("확인할 일이 없어요", "All caught up") }
        if state.screen == .assistant(.gemini) { return "Gemini · Antigravity" }
        if observeOnly {
            if !state.observingActivity { return tr("관찰 꺼짐", "Observation off") }
            if state.historyError { return tr("기록 확인 불가", "History unavailable") }
            return tr("아직 관찰된 작업이 없어요", "No activity yet")
        }
        return tr("첫 작업을 맡겨 보세요", "Assign your first task")
    }
    var description: String {
        if !state.sample && !state.storageReady { return tr("외장 디스크 접근을 허용해 주세요.", "Allow access to the project volume.") }
        if !state.search.isEmpty { return tr("다른 키워드로 검색해 보세요.", "Try a different keyword.") }
        if state.screen == .attention { return tr("승인이 필요하면 여기에 표시돼요.", "Approval requests will appear here.") }
        if state.screen == .assistant(.gemini) { return tr("Antigravity로 Gemini에 작업을 맡기세요.", "Assign a Gemini task via Antigravity.") }
        if observeOnly { return tr("연결한 폴더의 Claude Code 작업을 볼 수 있어요.", "View Claude Code sessions in connected folders.") }
        if case .assistant(let a) = state.screen, a.browserChat {
            return tr("새 대화에서 연결한 비서에게 바로 보내세요.", "Start a chat to message your linked assistant.")
        }
        if case .assistant(let a) = state.screen, a.personal {
            return tr("요청을 복사해 \(a.id)에 전달하고 결과를 붙여 넣으세요.", "Copy your request to \(a.id), then paste the result here.")
        }
        if state.workspace.folder == nil || state.workspace.folder == state.general {
            return tr("일반에서 바로 시작하거나 사이드바에 폴더를 추가하세요.",
                      "Start in General or add a folder in the sidebar.")
        }
        return tr("회의록을 첨부하고 할 일만 정리해 달라고 해 보세요.", "Attach meeting notes and ask for a list of action items.")
    }
}
