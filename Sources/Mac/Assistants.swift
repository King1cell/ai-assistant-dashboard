import SwiftUI
import UniformTypeIdentifiers

struct AgentGrid: View {
    let state: Dashboard
    @State private var editing: Assistant?

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(tr("비서", "Assistants")).font(.system(size: 12, weight: .medium))
                Spacer()
                if !state.sample {
                    Button { editing = .dots } label: {
                        Image(systemName: "person.crop.circle.badge.plus").frame(width: 24, height: 24)
                    }.buttonStyle(.plain).accessibilityLabel(tr("비서 설정", "Assistant settings"))
                        .help(tr("비서 설정", "Assistant settings"))
                }
            }.padding(.horizontal, 10).foregroundStyle(Color.quiet)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 6) {
                ForEach(Assistant.allCases) { agent in
                    let jobs = state.records.filter { $0.assistant == agent }
                    let working = jobs.contains { [.sending, .running, .stopping].contains($0.displayedStage) }
                    let waiting = jobs.contains { [.requested, .approval].contains($0.stage) }
                    let sent = jobs.contains { $0.stage == .delivered }
                    let status = working ? tr("진행 중", "Running") : waiting ? tr("확인 필요", "Review")
                        : sent ? tr("전달됨", "Sent") : ""
                    let selected = state.screen == .assistant(agent)
                    Button {
                        state.navigate(.assistant(agent))
                    } label: {
                        VStack(spacing: 7) {
                            Avatar(assistant: agent, picture: state.identity(agent).avatar,
                                   pose: working ? .working : waiting ? .waiting : .idle)
                                .overlay { if working { ActivityRing() } }
                                .overlay(alignment: .bottomTrailing) {
                                    if working {
                                        Image(systemName: "play.circle.fill").symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, Color.brandFill)
                                            .background(Circle().fill(Color.surface)).offset(x: 5, y: 5)
                                    }
                                }
                                .overlay(alignment: .topTrailing) {
                                    if waiting || (sent && !working) {
                                        Image(systemName: waiting ? "exclamationmark.circle.fill" : "paperplane.circle.fill")
                                            .symbolRenderingMode(.palette).foregroundStyle(Color.surface, waiting ? Color.warning : Color.primary)
                                            .background(Circle().fill(Color.surface)).offset(x: 5, y: -5)
                                    }
                                }
                            Text(shortName(agent))
                                .font(.system(size: 11, weight: working || selected ? .semibold : .regular))
                                .foregroundStyle(working || selected ? Color.brand : .primary).lineLimit(1).minimumScaleFactor(0.85)
                        }.frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(selected ? Color.selectionFill : .clear, in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(state.name(agent) + " " + status)
                        .accessibilityLabel(state.name(agent)).accessibilityValue(status)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .contextMenu {
                            if agent.personal && !state.sample {
                                Button(tr("비서 설정", "Assistant settings")) { editing = agent }
                                if agent == .duet, let duet = DuetApp.installed() {
                                    Button(tr("Duet 앱 열기", "Open Duet app")) {
                                        Task {
                                            if !(await duet.open()) { state.notice = AssistantLink.duetFailure }
                                        }
                                    }
                                } else if let url = state.identity(agent).destination(for: agent) {
                                    Button(tr("기존 비서 열기", "Open assistant")) {
                                        let identity = state.identity(agent)
                                        Task {
                                            if !(await AssistantLink.open(url, profile: identity.browserProfile)) {
                                                state.notice = AssistantLink.failure
                                            }
                                        }
                                    }
                                }
                            }
                        }
                }
            }
        }.sheet(item: $editing) { assistant in IdentityEditor(state: state, assistant: assistant) }
    }

    private func shortName(_ agent: Assistant) -> String {
        if !state.identity(agent).name.isEmpty { return state.name(agent) }
        return [.claude: "Claude", .muse: "Muse", .duet: "Duet", .dots: "Dots"][agent] ?? agent.id
    }
}

private struct ActivityRing: View {
    private let tint = Color.brand
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduced)) { time in
            RoundedRectangle(cornerRadius: 13).inset(by: -3)
                .stroke(AngularGradient(colors: reduced ? [tint, tint] : [tint.opacity(0.15), tint, tint.opacity(0.15)],
                                        center: .center, angle: .degrees(reduced ? 0 : time.date.timeIntervalSinceReferenceDate
                                            .truncatingRemainder(dividingBy: 1.6) * 225)), lineWidth: 2)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct IdentityEditor: View {
    let state: Dashboard
    @State private var assistant: Assistant
    @State private var identity: Identity
    @State private var message = ""
    private var syncing: Bool { assistant.browserChat && identity.syncProfile == true }
    private var busy: Bool { state.syncing.contains(assistant) }
    @Environment(\.dismiss) private var dismiss

    init(state: Dashboard, assistant: Assistant) {
        self.state = state
        _assistant = State(initialValue: assistant)
        _identity = State(initialValue: state.identity(assistant))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("비서 설정", "Assistant settings")).font(.title2.bold())
            Picker(tr("비서", "Assistant"), selection: $assistant) {
                ForEach([Assistant.dots, .muse, .duet]) { option in Text(option.id).tag(option) }
            }.pickerStyle(.segmented).labelsHidden()
                .disabled(identity != state.identity(assistant) || busy)
                .onChange(of: assistant) { _, next in identity = state.identity(next); message = "" }
            HStack {
                Avatar(assistant: assistant, picture: identity.avatar, animate: syncing)
                TextField(tr("이름", "Name"), text: $identity.name).disabled(syncing)
                if !syncing { Button(tr("사진 선택", "Choose photo")) { pickImage() } }
                if !syncing && identity.avatar != nil {
                    Button(tr("제거", "Remove")) { identity.avatar = nil }
                }
            }
            if assistant.browserChat {
                HStack {
                    Toggle(tr("원본 프로필 동기화", "Sync original profile"), isOn: Binding(
                        get: { syncing }, set: { identity.syncProfile = $0 }))
                    .toggleStyle(.switch).controlSize(.small).disabled(busy)
                    Spacer()
                    if busy {
                        ProgressView().controlSize(.small)
                    } else if syncing && identity == state.identity(assistant) {
                        Button(tr("지금 동기화", "Sync now")) {
                            let agent = assistant
                            Task {
                                await state.syncProfile(agent, fromSettings: true)
                                if agent == assistant { identity = state.identity(agent) }
                            }
                        }
                    }
                }
                if syncing { syncStatus }
            }
            if assistant == .duet, let duet = DuetApp.installed() {
                HStack {
                    Label("Claude Duet " + duet.version, systemImage: "macwindow")
                    Spacer()
                    AssistantLink(identity: identity, assistant: assistant)
                }
                DisclosureGroup(tr("보고서 대화 · 선택 사항", "Report chat · Optional")) {
                    webConnection
                }
            } else {
                webConnection
                AssistantLink(identity: identity, assistant: assistant)
            }
            Text(tr("내 지침", "My instructions")).font(.headline)
            TextEditor(text: $identity.instructions).disabled(syncing).frame(height: syncing ? 70 : 105).padding(6)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.line))
                .accessibilityLabel(tr("내 지침", "My instructions"))
            Text(syncing ? tr("15분마다 이름·사진·지침을 가져와요. 원본 앱에서 수정하세요.",
                              "Name, picture and instructions sync every 15 minutes. Edit in the original app.") :
                tr("이 Mac에만 저장해요. 원래 비서의 대화와 기억은 해당 서비스에 남아요. 지침은 보낼 때 선택할 수 있어요.",
                   "Saved locally. Chats and memory stay with the original service. Include instructions when needed."))
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.quiet)
            if !message.isEmpty { Text(message).foregroundStyle(Color.warning) }
            HStack {
                Button(tr("프로필 가져오기", "Import profile")) { importProfile() }.disabled(syncing || busy)
                    .help(tr("복사한 프로필 JSON 또는 사진을 가져와요.", "Import a copied profile JSON or image."))
                Spacer()
                Button(tr("취소", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("저장", "Save")) {
                    identity.name = identity.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    do {
                        if syncing && WebDestination(assistant, identity: identity) == nil { throw DashboardError.blocked }
                        try state.saveIdentity(identity, for: assistant)
                        dismiss()
                    }
                    catch { message = tr("공식 주소와 이름, 지침 길이를 확인해 주세요.", "Check the service URL, name and instructions.") }
                }.keyboardShortcut(.defaultAction).disabled(busy)
            }
        }.padding(24).frame(width: 495)
            .onAppear { state.editingProfile = true }
            .onDisappear {
                state.editingProfile = false
                Task { await state.syncProfiles() }
            }
    }

    @ViewBuilder private var webConnection: some View {
        Text(tr("기존 비서 주소", "Assistant link")).font(.headline)
        TextField(Identity().destination(for: assistant)?.absoluteString ?? "", text: $identity.address).disabled(busy)
        HStack {
            Text(tr("에고라이트 프로필", "Ego Lite profile"))
            TextField(assistant == .muse ? tr("프로필 이름 필수", "Profile name required") : tr("기본 프로필", "Default profile"),
                      text: Binding(get: { identity.egoProfile ?? "" }, set: { identity.egoProfile = $0 })).disabled(busy)
        }
    }

    @ViewBuilder private var syncStatus: some View {
        if identity != state.identity(assistant) {
            Text(tr("저장하면 원본으로 바뀌어요.", "Save to use the original profile."))
                .foregroundStyle(Color.quiet)
        } else if state.profileErrors.contains(assistant) {
            Text(tr("동기화 보류 · 기존 프로필 유지", "Sync paused · Previous profile kept"))
                .foregroundStyle(Color.warning)
        } else if let checked = state.profileChecks[assistant] {
            HStack(spacing: 6) {
                Text(state.motions[assistant] != nil ? tr("애니메이션", "Animated") : tr("정지 이미지", "Still image"))
                Text("·")
                Text(checked, style: .time)
            }.foregroundStyle(Color.quiet)
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .webP]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { identity.avatar = try Identity.thumbnail(Data(contentsOf: url, options: .mappedIfSafe)); message = "" }
        catch { message = tr("8MB 이하 사진을 골라 주세요.", "Choose an image up to 8 MB.") }
    }

    private func importProfile() {
        let board = NSPasteboard.general
        do {
            if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
                identity.avatar = try Identity.thumbnail(data)
            } else {
                guard let value = board.string(forType: .string), value.utf8.count <= 2_000_000,
                      let object = try JSONSerialization.jsonObject(with: Data(value.utf8)) as? Object,
                      object.text("service") == assistant.id else { throw DashboardError.blocked }
                var copy = identity
                copy.name = object.text("name") ?? identity.name
                copy.address = object.text("address") ?? identity.address
                copy.instructions = object.text("instructions") ?? identity.instructions
                guard copy.destination(for: assistant) != nil else { throw DashboardError.blocked }
                if let encoded = object.text("avatar") {
                    guard let data = Data(base64Encoded: encoded) else { throw DashboardError.attachment }
                    copy.avatar = try Identity.thumbnail(data)
                }
                identity = copy
            }
            message = ""
        } catch { message = tr("이 비서의 프로필 JSON이나 사진을 복사해 주세요.", "Copy a matching profile JSON or photo.") }
    }
}
