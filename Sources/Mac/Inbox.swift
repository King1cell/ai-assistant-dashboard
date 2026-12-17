import SwiftUI

struct Sidebar: View {
    let state: Dashboard
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Brand().padding(.horizontal, 8).padding(.bottom, 18)
            Button { state.managing = true } label: {
                HStack {
                    Image(systemName: "folder").accessibilityHidden(true)
                    Text(state.projectName).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption).foregroundStyle(Color.quiet)
                }.padding(10).background(Color.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 9))
            }.buttonStyle(.plain).help(tr("프로젝트 관리", "Manage project")).disabled(state.sample)
            Group {
                nav(.all, "tray", count: state.jobs.count)
                nav(.attention, "bell", count: state.jobs.filter { $0.displayedStage.needsAttention }.count)
                nav(.terminal, "terminal")
                nav(.usage, "gauge.with.dots.needle.33percent")
            }
            .padding(.top, 1)
            Divider().padding(.vertical, 10)
            Text(tr("비서", "Assistants")).foregroundStyle(Color.quiet)
                .font(.system(size: 12, weight: .medium)).padding(.horizontal, 10)
            ForEach(Assistant.allCases) { assistant in
                nav(.assistant(assistant), assistant.symbol, tint: assistant.tint)
            }
            Spacer(minLength: 4)
            Button { state.managing = true } label: {
                Label(tr("연결 관리", "Connections"), systemImage: "slider.horizontal.3")
                    .foregroundStyle(Color.quiet).padding(.horizontal, 10).padding(.vertical, 6)
            }.buttonStyle(.plain).disabled(state.sample)
        }.padding(.horizontal, 13).padding(.top, 18).padding(.bottom, 16)
            .background(Color.brand.opacity(0.045))
    }

    func nav(_ page: Screen, _ icon: String, count: Int? = nil, tint: Color = .quiet) -> some View {
        let selected = state.screen == page
        return Button { state.navigate(page) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(selected ? Color.brand : tint)
                    .accessibilityHidden(true)
                Text(page.title).fontWeight(selected ? .semibold : .regular)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)").monospacedDigit().font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
            }.frame(height: 32).padding(.horizontal, 10).contentShape(Rectangle())
                .background(selected ? Color.brand.opacity(0.115) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Inbox: View {
    @Bindable var state: Dashboard
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(state.screen.title).font(.system(size: 21, weight: .bold))
                Spacer()
                Button { state.compose() } label: {
                    Label(tr("새 작업", "New task"), systemImage: "plus")
                }.buttonStyle(.borderedProminent).disabled(state.active != nil || state.sample)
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
            if state.historyError || !state.workspace.observing {
                Label(state.historyError ? tr("기록을 읽을 수 없어요", "History unavailable")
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
                                        Image(systemName: job.assistant.symbol).foregroundStyle(job.assistant.tint)
                                            .accessibilityHidden(true)
                                        Text(job.assistant.id).fontWeight(.medium)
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
                                        Text(job.source).font(.system(size: 12))
                                    }.foregroundStyle(Color.quiet)
                                }.padding(13).contentShape(Rectangle())
                                    .background(picked ? Color.brand.opacity(0.08) : .clear,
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
                if let checked = state.inspection?.checked {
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
            if !state.sample && state.search.isEmpty && state.screen != .attention {
                if observeOnly || state.screen == .assistant(.gemini) {
                    Button(tr("연결 관리", "Connections")) { state.managing = true }
                } else {
                    Button(tr("새 작업", "New task")) { state.compose() }
                        .disabled(state.active != nil || state.sample).buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    var observeOnly: Bool { state.screen == .terminal || state.screen == .assistant(.claude) }
    var icon: String { observeOnly ? "terminal" : "tray" }
    var title: String {
        if !state.search.isEmpty { return tr("검색 결과 없음", "No matches") }
        if state.screen == .attention { return tr("확인할 일이 없어요", "All caught up") }
        if state.screen == .assistant(.gemini) { return "Gemini · Antigravity" }
        if observeOnly {
            if !state.workspace.observing { return tr("관찰 꺼짐", "Observation off") }
            if state.historyError { return tr("기록 확인 불가", "History unavailable") }
            return tr("아직 관찰된 작업이 없어요", "No activity yet")
        }
        return tr("첫 작업을 맡겨 보세요", "Assign your first task")
    }
    var description: String {
        if !state.search.isEmpty { return tr("다른 키워드로 검색해 보세요.", "Try a different keyword.") }
        if state.screen == .attention { return tr("승인이 필요하면 여기에 표시돼요.", "Approval requests will appear here.") }
        if state.screen == .assistant(.gemini) { return tr("지금은 사용량만 확인할 수 있어요.", "Only quota lookup is available.") }
        if observeOnly { return tr("이 폴더에서 시작한 Claude Code 작업이 여기에 표시돼요.", "Claude Code sessions from this folder appear here.") }
        if case .assistant(let a) = state.screen, a.manual {
            return tr("요청을 복사해 \(a.id)에 전달하고 결과를 붙여 넣으세요.", "Copy your request to \(a.id), then paste the result here.")
        }
        return tr("회의록을 첨부하고 할 일만 정리해 달라고 해 보세요.", "Attach meeting notes and ask for a list of action items.")
    }
}
