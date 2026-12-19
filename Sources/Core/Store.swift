import Foundation
import SQLite3

// Use one serial owner for each connection. A job and its JSONL cursor are one row.
final class Store {
    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private var dataVersion: Data?

    func otherWritersChanged() throws -> Bool {
        var next: Data?
        try run("PRAGMA data_version") { next = $0 }
        defer { dataVersion = next }
        return next != dataVersion
    }

    init(directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent("dashboard.sqlite")
        guard directory.resolvingSymlinksInPath().path == directory.standardizedFileURL.path,
              sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK
        else { throw DashboardError.storage }
        sqlite3_busy_timeout(db, 2500)
        try run("PRAGMA trusted_schema=OFF")
        try run("PRAGMA secure_delete=ON")
        try run("CREATE TABLE IF NOT EXISTS jobs(id TEXT PRIMARY KEY, body BLOB NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS reserved(id TEXT PRIMARY KEY)")
        try run("CREATE TABLE IF NOT EXISTS settings(id TEXT PRIMARY KEY, body BLOB NOT NULL)")
    }

    deinit { sqlite3_close(db) }

    private func run(_ sql: String, id: String? = nil, data: Data? = nil,
                     read: ((Data) throws -> Void)? = nil) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw DashboardError.storage }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        if let id, sqlite3_bind_text(statement, 1, id, -1, transient) != SQLITE_OK { throw DashboardError.storage }
        if let data {
            let rc = data.withUnsafeBytes { sqlite3_bind_blob(statement, 2, $0.baseAddress, Int32($0.count), transient) }
            guard rc == SQLITE_OK else { throw DashboardError.storage }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                if let read, let bytes = sqlite3_column_blob(statement, 0) {
                    try read(Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
                }
            default: throw DashboardError.storage
            }
        }
    }

    func reserve(_ id: UUID) throws {
        try run("INSERT INTO reserved VALUES(?)", id: id.uuidString)
    }

    func job(_ id: String) throws -> Job? {
        var found: Job?
        try run("SELECT body FROM jobs WHERE id=?", id: id) {
            found = try JSONDecoder().decode(Job.self, from: $0)
        }
        return found
    }

    func briefing() throws -> Briefing {
        var value = Briefing()
        try run("SELECT body FROM settings WHERE id='briefing'") {
            value = try JSONDecoder().decode(Briefing.self, from: $0)
        }
        return value
    }

    func saveBriefing(_ value: Briefing) throws {
        try run("INSERT OR REPLACE INTO settings VALUES(?,?)", id: "briefing", data: encoder.encode(value))
    }

    // Claim each source message before contacting Dots. Deleting a local job never re-arms delivery.
    func claimNews(_ id: String) throws -> Bool {
        try run("INSERT OR IGNORE INTO reserved VALUES(?)", id: id)
        return sqlite3_changes(db) == 1
    }

    func identities() throws -> [String: Identity] {
        var results: [String: Identity] = [:]
        try run("SELECT body FROM settings WHERE id='identities'") {
            results = try JSONDecoder().decode([String: Identity].self, from: $0)
        }
        return results
    }

    func saveIdentities(_ values: [String: Identity]) throws {
        try run("INSERT OR REPLACE INTO settings VALUES(?,?)", id: "identities", data: encoder.encode(values))
    }

    func dotRequest() throws -> DotRequest? {
        var request: DotRequest?
        try run("SELECT body FROM settings WHERE id='dotRequest'") {
            request = try JSONDecoder().decode(DotRequest.self, from: $0)
        }
        return request
    }

    func saveDotRequest(_ request: DotRequest?) throws {
        if let request {
            try run("INSERT OR REPLACE INTO settings VALUES(?,?)", id: "dotRequest", data: encoder.encode(request))
        } else {
            try run("DELETE FROM settings WHERE id='dotRequest'")
        }
    }

    // Keep animation frames out of ordinary profile reads and snippet imports.
    func animation(_ agent: Assistant) throws -> Data? {
        var data: Data?
        try run("SELECT body FROM settings WHERE id=?", id: "animation-" + agent.id) { data = $0 }
        return data
    }

    func saveAnimation(_ data: Data?, for agent: Assistant) throws {
        let id = "animation-" + agent.id
        if let data {
            try run("INSERT OR REPLACE INTO settings VALUES(?,?)", id: id, data: data)
        } else {
            try run("DELETE FROM settings WHERE id=?", id: id)
        }
    }

    func workspace() throws -> Workspace {
        var workspace = Workspace()
        try run("SELECT body FROM settings WHERE id='workspace'") {
            workspace = try JSONDecoder().decode(Workspace.self, from: $0)
        }
        return workspace
    }

    func save(_ workspace: Workspace) throws {
        try run("INSERT OR REPLACE INTO settings VALUES(?,?)", id: "workspace", data: encoder.encode(workspace))
    }

    func jobs() throws -> [Job] {
        var jobs: [Job] = []
        try run("SELECT body FROM jobs") { jobs.append(try JSONDecoder().decode(Job.self, from: $0)) }
        return jobs.sorted { $0.updated > $1.updated }
    }

    func insert(_ job: Job) throws {
        try run("INSERT INTO jobs VALUES(?,?)", id: job.id, data: encoder.encode(job))
    }

    func save(_ job: Job) throws {
        try run("INSERT OR REPLACE INTO jobs VALUES(?,?)", id: job.id, data: encoder.encode(job))
    }

    func remove(_ id: String) throws { try run("DELETE FROM jobs WHERE id=?", id: id) }

    func transaction(_ changes: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try changes()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }
}
