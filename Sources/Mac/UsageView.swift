import SwiftUI

extension Limit {
    var window: String {
        if let scope { return scope + tr(" 주간", " weekly") }
        if minutes == 10080 {
            return assistant == .claude ? tr("전체 주간", "Weekly (all)") : tr("주간", "Weekly")
        }
        if minutes % 60 == 0 { return tr("\(minutes / 60)시간", "\(minutes / 60)h") }
        return tr("\(minutes)분", "\(minutes)m")
    }
    var available: String {
        if let resets, resets <= Date() { return tr("다시 확인", "Refresh") }
        return "\(remaining)%"
    }
    var summary: String {
        (window + " " + available).replacingOccurrences(of: " ", with: "\u{00a0}")
    }
}

struct UsageView: View {
    let state: Dashboard
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text(tr("사용량", "Usage")).font(.system(size: 23, weight: .bold))
                    Spacer()
                    if state.checking { ProgressView().controlSize(.small) }
                    if let date = (state.lastCheck ?? state.inspection)?.checked { Text(date, style: .time).foregroundStyle(Color.quiet) }
                    Button(tr("새로고침", "Refresh")) { Task { await state.refresh() } }.disabled(state.checking || state.sample)
                }
                ActivityUsage(state: state)
                Text(tr("남은 한도", "Remaining quota")).font(.title3.bold())
                ForEach([Assistant.codex, .gemini, .claude]) { assistant in
                    HStack(alignment: .top, spacing: 12) {
                        Avatar(assistant: assistant)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(assistant.id).font(.system(size: 15, weight: .semibold))
                            Text(source(assistant)).foregroundStyle(Color.quiet)
                            let limits = state.limits(for: assistant)
                            if limits.isEmpty {
                                Text(unavailable(assistant)).foregroundStyle(Color.quiet)
                            } else {
                                ForEach(limits) { limit in
                                    HStack(spacing: 16) {
                                        Text(limit.window).frame(minWidth: 72, alignment: .leading)
                                        Text(limit.available).font(.headline).monospacedDigit().foregroundStyle(Color.brand)
                                        Spacer()
                                        if let date = limit.resets {
                                            Text(tr("갱신 ", "Resets ") + date.formatted(.dateTime.month().day().hour().minute()))
                                                .monospacedDigit().foregroundStyle(Color.quiet)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("앱 기록 · 모든 폴더", "App activity · All folders")).font(.headline)
                    InfoLine(tr("연결 확인", "Connection checks"), "\(state.workspace.lookups)")
                    InfoLine(tr("작업 제출 시도", "Submission attempts"), "\(state.workspace.submissions)")
                    Text(tr("사용량은 각 작업에서 확인하세요. 비서가 내부에서 모델을 부른 횟수는 알 수 없어요.",
                            "See each task for token usage. Internal model calls are unknown."))
                        .foregroundStyle(Color.quiet)
                }
            }.frame(maxWidth: 760).padding(36).frame(maxWidth: .infinity)
        }
    }

    func unavailable(_ assistant: Assistant) -> String {
        if state.checking { return tr("확인 중", "Checking") }
        switch assistant {
        case .codex:
            return LocalTool.codex == nil ? tr("데스크톱 앱을 찾을 수 없어요.", "Desktop app not found.")
                : tr("한도 응답 없음 · 로그인 확인", "No quota reported · Check sign-in")
        case .gemini:
            return LocalTool.antigravity == nil ? tr("Antigravity 연결 안 됨", "Antigravity not connected")
                : tr("한도 응답 없음 · Antigravity 확인", "No quota reported · Check Antigravity")
        case .claude:
            return LocalTool.claude == nil ? tr("Claude Code 연결 안 됨", "Claude Code not connected")
                : tr("한도 미확인 · Claude Code에서 /usage 확인", "Quota unavailable · Check /usage in Claude Code")
        default: return tr("미확인", "Unknown")
        }
    }

    func source(_ assistant: Assistant) -> String {
        switch assistant {
        case .codex: tr("Codex 데스크톱 · 계정 한도", "Codex desktop · Account limits")
        case .gemini: tr("Antigravity · Gemini 모델 공유", "Antigravity · Shared across Gemini models")
        case .claude: tr("Claude Code · 구독 한도", "Claude Code · Plan limits")
        default: ""
        }
    }
}

struct UsageSummary: View {
    let entries: [UsageLedger.Entry]

    var body: some View {
        let totals = UsageTotals(entries)
        VStack(alignment: .leading, spacing: 8) {
            if let sum = totals.usage {
                InfoLine(tr("입력", "Input"), tokens(sum.input))
                InfoLine(tr("출력", "Output"), tokens(sum.output))
                if let cached = sum.cached { InfoLine(tr("캐시 읽기", "Cache read"), tokens(cached)) }
                if let written = sum.cacheWrite, written > 0 {
                    InfoLine(tr("캐시 쓰기", "Cache write"), tokens(written))
                }
            }
            if totals.missing > 0 {
                Text(tr("미보고 \(totals.missing)건", "Unreported · \(totals.missing)")).foregroundStyle(Color.quiet)
            }
            if totals.included > 0 {
                Text(tr("상위 합계에 포함 \(totals.included)건", "Included in parent · \(totals.included)")).foregroundStyle(Color.quiet)
            }
            if totals.unresolved > 0 {
                Text(tr("합산 보류 \(totals.unresolved)건", "Unresolved · \(totals.unresolved)")).foregroundStyle(Color.warning)
            }
        }.monospacedDigit()
    }

    private func tokens(_ value: Int) -> String { value.formatted() + tr(" 토큰", " tokens") }
}

private struct ActivityUsage: View {
    let state: Dashboard
    @State private var category = Category.tasks
    @State private var project: String?
    @State private var model: String?
    @State private var days = 0

    private enum Category: CaseIterable {
        case tasks, auxiliary, terminal
        var name: String {
            switch self {
            case .tasks: tr("작업", "Tasks")
            case .auxiliary: tr("부가 호출", "Auxiliary")
            case .terminal: tr("터미널", "Terminal")
            }
        }
        static func of(_ job: Job) -> Self {
            job.auxiliary != nil ? .auxiliary : job.external ? .terminal : .tasks
        }
    }

    private var cutoff: Date {
        guard days > 0 else { return .distantPast }
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: Date())) ?? .distantPast
    }

    var body: some View {
        let ledger = UsageLedger(state.records)
        let since = cutoff
        let filtered = ledger.entries.filter { item in
            let job = item.job
            return (project == nil || job.project == project) && job.started >= since &&
                   (model == nil || job.usageModel == model)
        }
        let groups = Dictionary(grouping: filtered) { Category.of($0.job) }
        let rows = groups[category] ?? []
        VStack(alignment: .leading, spacing: 14) {
            filters(ledger.entries)
            Picker(tr("사용 내역", "Activity"), selection: $category) {
                ForEach(Category.allCases, id: \.self) { tab in
                    Text(tab.name + " \(groups[tab]?.count ?? 0)").tag(tab)
                }
            }.pickerStyle(.segmented).labelsHidden()
            if rows.isEmpty {
                Text(tr("조건에 맞는 기록 없음", "No matching activity")).foregroundStyle(Color.quiet)
            } else {
                if category == .terminal {
                    Text(tr("관찰한 세션별 마지막 응답 기준", "Latest response per observed session"))
                        .foregroundStyle(Color.quiet)
                } else if category == .auxiliary {
                    Text(tr("연결한 폴더에서 확인된 기록 호출", "Logging calls observed in connected folders"))
                        .foregroundStyle(Color.quiet)
                }
                UsageSummary(entries: rows)
                    .padding(14).background(Color.raised, in: RoundedRectangle(cornerRadius: 10))
                LazyVStack(spacing: 10) {
                    ForEach(rows) { item in row(item) }
                }
            }
        }
    }

    private func filters(_ entries: [UsageLedger.Entry]) -> some View {
        let models = Set(entries.map { $0.job.usageModel }).sorted()
        return HStack(spacing: 12) {
            Picker(tr("프로젝트", "Project"), selection: $project) {
                Text(tr("모든 프로젝트", "All projects")).tag(String?.none)
                ForEach(state.workspace.projects) { item in
                    Text(state.projectLabel(item.path)).tag(Optional(item.path))
                }
            }
            Picker(tr("기간", "Period"), selection: $days) {
                Text(tr("전체 기간", "All time")).tag(0)
                Text(tr("오늘", "Today")).tag(1)
                Text(tr("최근 7일", "Last 7 days")).tag(7)
                Text(tr("최근 30일", "Last 30 days")).tag(30)
            }
            Picker(tr("모델", "Model"), selection: $model) {
                Text(tr("모든 모델", "All models")).tag(String?.none)
                ForEach(models, id: \.self) { name in Text(name).tag(Optional(name)) }
            }
        }.labelsHidden()
        .onChange(of: models) { _, names in
            if let model, !names.contains(model) { self.model = nil }
        }
        .onChange(of: state.workspace.projects) { _, projects in
            if let project, !projects.contains(where: { $0.path == project }) { self.project = nil }
        }
    }

    private func row(_ item: UsageLedger.Entry) -> some View {
        let job = item.job
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button(job.title) { state.showJob(job) }.buttonStyle(.plain).lineLimit(1).font(.headline)
                Spacer()
                Text(job.updated, format: .dateTime.month().day().hour().minute())
            }
            HStack {
                Text(job.source)
                Text(job.usageModel).lineLimit(1)
                Spacer()
                Text(state.projectLabel(job.project)).lineLimit(1)
            }.foregroundStyle(Color.quiet)
            if let hook = job.auxiliary {
                if let parent = state.records.first(where: {
                    $0.project == job.project && $0.assistant == hook.source && $0.thread?.lowercased() == hook.parent
                }) {
                    Button(tr("원래 작업 · ", "Source · ") + parent.title) { state.showJob(parent) }.lineLimit(1)
                }
                if hook.count > 0 { Text(tr("응답 \(hook.count)건", "\(hook.count) replies")) }
            }
            if item.status == .included { Text(tr("상위 합계에 포함", "Included in parent")).foregroundStyle(Color.quiet) }
            if item.status == .unresolved {
                Text(job.sessionUsage == nil ? tr("포함 범위 미확정", "Coverage unknown") :
                     tr("세션 누적값만 확인됨", "Session total only")).foregroundStyle(Color.warning)
            }
            if let usage = job.usage {
                HStack {
                    Text(tr("입력 ", "In ") + usage.input.formatted())
                    Text(tr("출력 ", "Out ") + usage.output.formatted())
                    if let n = usage.cached { Text(tr("캐시 읽기 ", "Cache read ") + n.formatted()) }
                    if let n = usage.cacheWrite { Text(tr("쓰기 ", "Written ") + n.formatted()) }
                }.monospacedDigit().font(.callout)
            } else if item.status == .missing {
                Text(tr("사용량 미확인", "Usage unknown")).foregroundStyle(Color.quiet)
            }
        }.padding(14).background(Color.brand.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }
}

private extension Job {
    var usageModel: String { model ?? assistant.id + tr(" · 모델 미보고", " · Model unknown") }
}
