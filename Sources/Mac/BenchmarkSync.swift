import Foundation
import Security

private enum BenchmarkKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.king1cell.assistant-dashboard.benchmarks",
         kSecAttrAccount as String: "artificialanalysis.ai"]
    }

    static func read() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data,
              let key = String(data: data, encoding: .utf8) else { throw DashboardError.storage }
        return key
    }
}

private final class BenchmarkHTTP: NSObject, URLSessionTaskDelegate {
    // A redirect must never forward credentials to a different target.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config, delegate: BenchmarkHTTP(), delegateQueue: nil)
    }

    private static func download(_ request: URLRequest, using session: URLSession) async throws -> Data {
        let (stream, reply) = try await session.bytes(for: request)
        guard let http = reply as? HTTPURLResponse else { throw DashboardError.noReply }
        if [401, 403].contains(http.statusCode) { throw DashboardError.blocked }
        guard http.statusCode == 200, http.expectedContentLength <= 4194304 else { throw DashboardError.noReply }
        var bytes = Data()
        for try await byte in stream {
            guard bytes.count < 4194304 else { throw DashboardError.noReply }
            bytes.append(byte)
        }
        return bytes
    }

    // Discover published configurations before fetching scores. Keep one MCP request in flight.
    static func profiles(for due: Set<String>) async -> (found: [String: BenchLeaderProfile], missing: Set<String>) {
        let session = session()
        defer { session.invalidateAndCancel() }
        var found = [String: BenchLeaderProfile]()
        var missing = Set<String>()
        var published = Set<String>()
        func discover(_ query: String, _ wanted: Set<String>) async throws {
            let bytes = try await download(BenchLeaderProfile.search(query), using: session)
            let result = try BenchLeaderProfile.configurations(bytes, query: query)
            published.formUnion(wanted.intersection(result.keys))
            let unmatched = wanted.subtracting(result.keys)
            if !result.truncated { missing.formUnion(unmatched); return }
            // A family may exceed the search limit. Check omitted models by exact ID.
            let omitted = Dictionary(grouping: unmatched) { String($0.prefix { $0 != "@" }) }
            for (id, keys) in omitted where id != query {
                try Task.checkCancellation()
                try await discover(id, Set(keys))
            }
        }
        let families = Dictionary(grouping: due) { $0.split(separator: "-").prefix(2).joined(separator: "-") }
        for (family, keys) in families {
            if Task.isCancelled { break }
            try? await discover(family, Set(keys))
        }
        var keys = published.sorted().makeIterator()
        while !Task.isCancelled, let first = keys.next() {
            let second = keys.next()
            do {
                let request = try BenchLeaderProfile.request(for: first, pairedWith: second)
                let bytes = try await download(request, using: session)
                let scores = try BenchLeaderProfile.read(bytes, for: first, pairedWith: second)
                found.merge(scores) { _, new in new }
            } catch { continue } // Keep the last valid release for this pair.
        }
        return (found, missing)
    }

    static func fetch(_ source: BenchmarkSource, key: String? = nil) async throws -> BenchmarkBoard {
        guard source != .benchLeader else { throw DashboardError.blocked }
        let session = session()
        defer { session.invalidateAndCancel() }
        var board = BenchmarkBoard()
        for page in 1...16 {
            try Task.checkCancellation()
            var request = URLRequest(url: source.endpoint(page: page))
            if source == .artificialAnalysis {
                guard let key, !key.isEmpty else { throw DashboardError.blocked }
                request.setValue(key, forHTTPHeaderField: "x-api-key")
            }
            let bytes = try await download(request, using: session)
            if try !board.append(bytes, source: source, page: page) {
                guard source == .artificialAnalysis || !board.scores.isEmpty else { throw DashboardError.noReply }
                return board
            }
        }
        throw DashboardError.noReply
    }
}

@MainActor final class BenchmarkSync {
    private var data = BenchmarkSet()
    private var working = false
    private var cache: URL?
    private var next = Date.distantPast
    private var models = Set<String>()
    func open(_ folder: URL) {
        let file = folder.appendingPathComponent("benchmarks.json")
        cache = file
        if let bytes = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(BenchmarkSet.self, from: bytes) {
            data = saved
            data.boards[.benchLeader] = nil // Drop the obsolete top-100 JSON cache.
            models = Set((saved.profiles ?? [:]).keys).union((saved.unpublished ?? [:]).keys)
        }
    }

    // Revalidate public IDs before using the disk cache for a remote lookup.
    private static func allowed(_ key: String) -> Bool {
        let parts = key.components(separatedBy: "@")
        guard parts.count == 2, ModelChoice.levels.contains(parts[1]) else { return false }
        return PlanAccess.agents.contains { agent in
            let choice = ModelChoice(agent: agent, model: parts[0], effort: parts[1])
            return BenchLeaderProfile.key(for: choice) == key
        }
    }

    func refresh() async {
        guard !working, let cache else { return }
        let catalog = cache.deletingLastPathComponent().appendingPathComponent("benchmark-models.json")
        if let bytes = try? Data(contentsOf: catalog), let keys = try? JSONDecoder().decode([String].self, from: bytes) {
            if !models.isSuperset(of: keys) { next = .distantPast }
            models.formUnion(keys)
        }
        guard Date() >= next else { return }
        let requested = models.filter(Self.allowed)
        working = true
        defer { working = false }
        var failed = false
        var updated = data
        next = Date().addingTimeInterval(86400)
        var profiles = (updated.profiles ?? [:]).filter { $0.value.checked.timeIntervalSinceNow > -7 * 86400 }
        var missing = (updated.unpublished ?? [:]).filter { $0.value.timeIntervalSinceNow > -86400 }
        let due = requested.filter { missing[$0] == nil && (profiles[$0]?.checked ?? .distantPast).timeIntervalSinceNow <= -86400 }
        if !due.isEmpty {
            let result = await BenchmarkHTTP.profiles(for: due)
            guard !Task.isCancelled else { return }
            if result.found.count + result.missing.count != due.count { failed = true }
            for key in result.missing { missing[key] = Date(); profiles[key] = nil }
            for (key, profile) in result.found { profiles[key] = profile; missing[key] = nil }
        }
        updated.unpublished = missing
        updated.profiles = profiles
        for id in requested {
            if let last = profiles[id]?.checked ?? missing[id], last.timeIntervalSinceNow > -86400 {
                next = min(next, last.addingTimeInterval(86400))
            }
        }
        for source in BenchmarkSource.allCases where source != .benchLeader {
            let board = updated.boards[source]
            let needsCoverage = source == .artificialAnalysis && board?.coverage == nil
            if let last = board?.checked, !needsCoverage, last > Date().addingTimeInterval(-86400) {
                next = min(next, last.addingTimeInterval(86400))
                continue
            }
            do {
                var key: String?
                if source == .artificialAnalysis {
                    key = try await Task.detached { try BenchmarkKey.read() }.value
                    if key == nil { updated.boards[source] = nil; continue }
                }
                let result = try await BenchmarkHTTP.fetch(source, key: key)
                updated.boards[source] = result
            } catch {
                if Task.isCancelled { return }
                failed = true
            }
        }
        if failed { next = min(next, Date().addingTimeInterval(3600)) }
        data = updated
        do { try JSONEncoder().encode(data).write(to: cache, options: .atomic) }
        catch { next = Date().addingTimeInterval(3600) }
    }
}
