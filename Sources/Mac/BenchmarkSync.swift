import Foundation
import Observation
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

    static func save(_ key: String) throws {
        let attributes: [String: Any] = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var q = query.merging(attributes) { _, new in new }
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw DashboardError.storage }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw DashboardError.storage }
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

@Observable @MainActor final class BenchmarkSync {
    private(set) var data = BenchmarkSet()
    private(set) var working = false
    private(set) var connected = false
    private(set) var message: String?
    private var cache: URL?
    private var next = Date.distantPast
    private(set) var models = Set<String>()
    var currentProfiles: [BenchLeaderProfile] {
        models.compactMap { data.profiles?[$0] }.filter { $0.checked.timeIntervalSinceNow > -7 * 86400 }
    }

    func use(_ options: [Assistant: [ModelOption]]) {
        let ids = Set(options.values.joined().flatMap(\.configurations).compactMap(BenchLeaderProfile.key))
        guard models != ids else { return }
        models = ids
        next = .distantPast
    }

    func open(_ folder: URL) {
        let file = folder.appendingPathComponent("benchmarks.json")
        cache = file
        if let bytes = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(BenchmarkSet.self, from: bytes) {
            data = saved
            data.boards[.benchLeader] = nil // Drop the obsolete top-100 JSON cache.
            connected = saved.boards[.artificialAnalysis] != nil
        }
    }

    func refresh(force: Bool = false) async {
        guard !working, force || Date() >= next else { return }
        working = true
        let requested = models
        defer {
            working = false
            if models != requested { Task { await refresh() } }
        }
        message = nil
        var failed = [String]()
        var updated = data
        next = Date().addingTimeInterval(86400)
        var profiles = (updated.profiles ?? [:]).filter { $0.value.checked.timeIntervalSinceNow > -7 * 86400 }
        var missing = (updated.unpublished ?? [:]).filter { $0.value.timeIntervalSinceNow > -86400 }
        let due = requested.filter { force || (missing[$0] == nil && (profiles[$0]?.checked ?? .distantPast).timeIntervalSinceNow <= -86400) }
        if !due.isEmpty {
            let result = await BenchmarkHTTP.profiles(for: due)
            guard !Task.isCancelled else { return }
            if result.found.count + result.missing.count != due.count { failed.append(BenchmarkSource.benchLeader.title) }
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
            if let last = board?.checked, !force, !needsCoverage, last > Date().addingTimeInterval(-86400) {
                next = min(next, last.addingTimeInterval(86400))
                continue
            }
            do {
                var key: String?
                if source == .artificialAnalysis {
                    key = try await Task.detached { try BenchmarkKey.read() }.value
                    connected = key != nil
                    if key == nil { updated.boards[source] = nil; continue }
                }
                let result = try await BenchmarkHTTP.fetch(source, key: key)
                updated.boards[source] = result
            } catch {
                if Task.isCancelled { return }
                failed.append(source.title)
            }
        }
        if !failed.isEmpty {
            next = min(next, Date().addingTimeInterval(3600))
            message = failed.joined(separator: ", ") + tr(" 갱신 실패", " update failed")
        }
        data = updated
        persist()
    }

    func connect(_ input: String) async {
        guard !working else { return }
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 1024, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            message = tr("키를 확인하세요.", "Check the key.")
            return
        }
        working = true
        defer { working = false }
        do {
            let result = try await BenchmarkHTTP.fetch(.artificialAnalysis, key: key)
            try await Task.detached { try BenchmarkKey.save(key) }.value
            connected = true
            data.boards[.artificialAnalysis] = result
            message = tr("무료 Data API 연결됨", "Free Data API connected")
            persist()
        } catch DashboardError.storage {
            message = tr("키체인 저장 실패", "Could not save to Keychain")
        } catch DashboardError.blocked {
            message = tr("키 또는 API 접근 권한 확인 필요", "Check the API key and access")
        } catch { message = tr("조회 실패 · 기존 연결 유지", "Lookup failed · Previous connection retained") }
    }

    func disconnect() async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            try await Task.detached { try BenchmarkKey.remove() }.value
            data.boards[.artificialAnalysis] = nil
            connected = false
            message = nil
            persist()
        } catch { message = tr("키체인 삭제 실패", "Could not remove from Keychain") }
    }

    private func persist() {
        guard let cache else { return }
        do { try JSONEncoder().encode(data).write(to: cache, options: .atomic) }
        catch { message = tr("벤치마크 저장 실패", "Could not save benchmarks") }
    }
}
