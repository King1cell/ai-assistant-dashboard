import Foundation
import CryptoKit

struct ClaudeHistory {
    let root: URL
    init(root: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects")) {
        self.root = root
    }

    static func slug(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.utf16.map { code in
            switch code {
            case 48...57, 65...90, 97...122: return String(UnicodeScalar(code)!)
            default: return "-"
            }
        }.joined()
    }

    static func cutoff(_ workspace: Workspace) -> Date {
        max(workspace.since, Date().addingTimeInterval(-30 * 86400))
    }

    func changes(in workspace: Workspace, previous: [Job], excluding: Set<String> = [],
                 onReadError: () -> Void = {}) throws -> [Job] {
        guard workspace.observing, let path = workspace.folder else { return [] }
        let folder = root.appendingPathComponent(Self.slug(path))
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: path) else { throw DashboardError.connection }
        guard fm.fileExists(atPath: folder.path) else {
            if !fm.isReadableFile(atPath: root.path) { throw DashboardError.connection }
            return []
        }
        guard folder.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().appendingPathComponent(Self.slug(path)).path
        else { throw DashboardError.connection }
        let cutoff = Self.cutoff(workspace)
        let prior = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        var updates = [Job]()
        for url in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try Task.checkCancellation()
            let session = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "jsonl", UUID(uuidString: session) != nil, !excluding.contains(session) else { continue }
            guard let meta = try? fm.attributesOfItem(atPath: url.path) else { onReadError(); continue }
            guard meta[.type] as? FileAttributeType == .typeRegular,
                  let changed = meta[.modificationDate] as? Date, changed >= cutoff,
                  let inode = (meta[.systemFileNumber] as? NSNumber)?.uint64Value,
                  let size = (meta[.size] as? NSNumber)?.uint64Value else { continue }
            let id = "claude-" + SHA256.hash(data: Data((path.precomposedStringWithCanonicalMapping + "/" + session).utf8))
                .map { String(format: "%02x", $0) }.joined()
            var job = prior[id] ?? Job(id: id, project: path, assistant: .claude, stage: .unknown,
                                       updated: .distantPast, thread: session)
            if job.historyVersion == 2, let cursor = job.cursor, cursor.file == inode, cursor.offset == size, cursor.modified == changed { continue }
            if job.historyVersion != 2 || job.cursor?.file != inode || size <= (job.cursor?.offset ?? 0) {
                job = Job(id: id, project: path, assistant: .claude, stage: .unknown,
                          updated: .distantPast, thread: session, historyVersion: 2)
                job.cursor = Cursor(file: inode, modified: changed)
            }
            job.cursor?.modified = changed
            do { try read(url, into: &job, cutoff: cutoff) }
            catch { try Task.checkCancellation(); onReadError(); continue }
            if job.updated >= cutoff, job != prior[id] { updates.append(job) }
        }
        return updates
    }

    // Only examine the first SDK prompt in memory for a known log hook. Persist no body.
    private struct Entry: Decodable {
        struct Message: Decodable {
            struct Tokens: Decodable {
                let input_tokens: Int
                let output_tokens: Int
                let cache_read_input_tokens: Int?
                let cache_creation_input_tokens: Int?
            }
            let id: String?
            let model: String?
            let stop_reason: String?
            let usage: Tokens?
        }
        let type: String
        let sessionId: String
        let cwd: String
        let timestamp: String
        let entrypoint: String?
        let isSidechain: Bool?
        let message: Message?
    }

    private func read(_ url: URL, into job: inout Job, cutoff: Date) throws {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw DashboardError.connection }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_ino == job.cursor?.file else { throw DashboardError.connection }
        try file.seek(toOffset: job.cursor?.offset ?? 0)
        let date = ISO8601DateFormatter()
        date.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        let decoder = JSONDecoder()
        var pending = Data()
        var skipping = false
        while let block = try file.read(upToCount: 65536), !block.isEmpty {
            try Task.checkCancellation()
            pending.append(block)
            while let end = pending.firstIndex(of: 10) {
                let line = pending[..<end]
                pending = pending[(end + 1)...]
                job.cursor?.offset = try file.offset() - UInt64(pending.count)
                if skipping { skipping = false; continue }
                guard let row = try? decoder.decode(Entry.self, from: line),
                      row.cwd == job.project, row.sessionId == job.thread, row.isSidechain != true,
                      let time = date.date(from: row.timestamp) ?? plain.date(from: row.timestamp),
                      time >= cutoff, time >= job.updated else { continue }
                switch row.type {
                case "user":
                    if job.updated == .distantPast, row.entrypoint == "sdk-cli",
                       let data = try? JSONSerialization.jsonObject(with: line) as? Object,
                       let text = data.object("message").text("content") {
                        job.auxiliary = Auxiliary(firstMessage: text)
                    }
                    job.stage = .running
                case "assistant":
                    guard let message = row.message else { continue }
                    job.model = message.model ?? job.model
                    job.stage = ["end_turn","stop_sequence"].contains(message.stop_reason ?? "") ? .finished : .running
                    if let usage = message.usage {
                        let amount = Usage(input: usage.input_tokens, output: usage.output_tokens,
                                           cached: usage.cache_read_input_tokens, cacheWrite: usage.cache_creation_input_tokens)
                        if var hook = job.auxiliary {
                            hook.record(amount, id: message.id)
                            job.usage = hook.usage
                            job.auxiliary = hook
                        } else { job.usage = amount }
                    }
                default: continue
                }
                job.updated = time
            }
            if pending.count > 4_194_304 {
                skipping = true
                pending.removeAll()
            }
        }
    }
}
