import Foundation

struct Project: Codable, Identifiable, Equatable {
    let path: String
    var observing: Bool
    var since = Date.distantPast
    var id: String { path }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

// A nil selection means the combined inbox. It is never passed to a provider.
struct Workspace: Codable {
    private(set) var projects: [Project] = []
    private(set) var folder: String?
    private var cleared: [String: Date] = [:]
    var lastChats: [String: String] = [:]
    var lookups = 0
    var submissions = 0
    // Only the exhaustion deadlines are needed for offline recommendations.
    private var blockedUntil: [String: Date] = [:]

    func exhausted(_ agent: Assistant) -> Bool {
        (blockedUntil[agent.id] ?? .distantPast) > Date()
    }

    mutating func recordQuota(_ limits: [Limit], for agent: Assistant, blocked: Bool = false) {
        // A model or product can be out of quota while the rest of the account is usable.
        let shared = limits.filter { $0.scope == nil }
        let deadlines = shared.filter { $0.remaining == 0 }.map { $0.resets ?? Date.distantFuture }
        if !deadlines.isEmpty || blocked {
            blockedUntil[agent.id] = deadlines.max() ?? .distantFuture
        } else if !shared.isEmpty {
            blockedUntil.removeValue(forKey: agent.id)
        }
    }

    init(folder: String? = nil, observing: Bool = false, since: Date = .distantPast) {
        if let folder {
            projects = [Project(path: folder, observing: observing, since: since)]
            self.folder = folder
        }
    }

    private enum CodingKeys: String, CodingKey { case projects, folder, lookups, submissions, cleared, lastChats, blockedUntil }
    private enum LegacyKeys: String, CodingKey { case observing, since }

    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        folder = try data.decodeIfPresent(String.self, forKey: .folder)
        lookups = try data.decodeIfPresent(Int.self, forKey: .lookups) ?? 0
        submissions = try data.decodeIfPresent(Int.self, forKey: .submissions) ?? 0
        blockedUntil = try data.decodeIfPresent([String: Date].self, forKey: .blockedUntil) ?? [:]
        lastChats = try data.decodeIfPresent([String: String].self, forKey: .lastChats) ?? [:]
        cleared = try data.decodeIfPresent([String: Date].self, forKey: .cleared) ?? [:]
        if let saved = try data.decodeIfPresent([Project].self, forKey: .projects) {
            projects = saved
            if !projects.contains(where: { $0.path == folder }) { folder = nil }
        } else if let folder {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let read = try legacy.decodeIfPresent(Bool.self, forKey: .observing) ?? false
            let cutoff = try legacy.decodeIfPresent(Date.self, forKey: .since) ?? .distantPast
            projects = [Project(path: folder, observing: read, since: cutoff)]
        }
    }

    private var selection: Int? { projects.firstIndex { $0.path == folder } }
    var observing: Bool {
        get { selection.map { projects[$0].observing } ?? projects.contains(where: \.observing) }
        set { if let selection { projects[selection].observing = newValue } }
    }
    var since: Date { selection.map { projects[$0].since } ?? .distantPast }

    func includes(_ path: String) -> Bool { projects.contains { $0.path == path } }

    mutating func add(_ path: String, observing: Bool) {
        guard !includes(path) else { return }
        let since = cleared.removeValue(forKey: path) ?? .distantPast
        projects.append(Project(path: path, observing: observing, since: since))
    }

    mutating func select(_ path: String?) {
        if let path, !includes(path) { return }
        folder = path
    }

    mutating func setObservation(_ enabled: Bool, in path: String, clear: Bool = false) {
        guard let index = projects.firstIndex(where: { $0.path == path }) else { return }
        projects[index].observing = enabled
        if clear { projects[index].since = Date() }
    }

    mutating func disconnect(_ path: String) {
        if let cutoff = projects.first(where: { $0.path == path })?.since, cutoff > .distantPast {
            cleared[path] = cutoff
        }
        projects.removeAll { $0.path == path }
        if folder == path { folder = nil }
    }

    func visible(_ records: [Job]) -> [Job] {
        if let folder { return records.filter { $0.project == folder } }
        let connected = Set(projects.map(\.path))
        return records.filter { connected.contains($0.project) }
    }
}
