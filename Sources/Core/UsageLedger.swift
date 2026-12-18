import Foundation

// A shared conversation or handoff group is not evidence of overlapping token counts.
// Only a report which identifies the actual child attempts may declare coverage.
enum UsageScope: Codable, Equatable {
    case includes([String])
    case unclear([String])
}

struct UsageLedger {
    enum Status { case counted, missing, included, unresolved }
    struct Entry: Identifiable {
        let job: Job
        let status: Status
        var id: String { job.id }
        var amount: Usage? { status == .counted ? job.usage : nil }
    }

    let entries: [Entry]

    init(_ jobs: [Job]) {
        // A provider turn can be observed by two callers. A session alone can have many turns.
        struct Key: Hashable {
            let assistant: Assistant
            let session: String?
            let turn: String
            init(_ job: Job) {
                assistant = job.assistant
                if let thread = job.thread, let turn = job.turn ?? job.promptOrdinal.map(String.init),
                   !thread.isEmpty, !turn.isEmpty {
                    self.session = thread
                    self.turn = turn
                } else {
                    self.session = nil
                    self.turn = job.id
                }
            }
        }
        var seen = [Key: Int]()
        var aliases = [String: String]()
        var rows = [Job]()
        for job in jobs where job.countsAsSubmission || job.auxiliary != nil {
            let key = Key(job)
            if let i = seen[key] {
                aliases[job.id] = rows[i].id
                if let usage = job.usage, rows[i].usage == nil || rows[i].updated < job.updated {
                    rows[i].usage = usage
                    rows[i].usageScope = job.usageScope
                }
            } else {
                seen[key] = rows.count
                rows.append(job)
                aliases[job.id] = job.id
            }
        }

        var owners = [String: String]()
        var uncertain = Set<String>()
        for row in rows {
            guard let scope = row.usageScope else { continue }
            switch scope {
            case .unclear(let ids):
                uncertain.insert(row.id)
                uncertain.formUnion(ids.compactMap { aliases[$0] })
            case .includes(let ids):
                guard row.usage != nil else { continue }
                for id in ids.compactMap({ aliases[$0] }) {
                    if let other = owners[id], other != row.id {
                        uncertain.formUnion([id, row.id, other])
                    } else {
                        owners[id] = row.id
                    }
                }
            }
        }
        // An inconsistent chain must not turn a cycle or an ambiguous total into zero.
        for id in owners.keys {
            var path = Set([id])
            var current = id
            while let parent = owners[current] {
                if !path.insert(parent).inserted || uncertain.contains(parent) {
                    uncertain.formUnion(path)
                    break
                }
                current = parent
            }
        }
        entries = rows.map { job in
            let status: Status
            if uncertain.contains(job.id) || (job.sessionUsage != nil && job.usage == nil) { status = .unresolved }
            else if job.usage == nil { status = .missing }
            else if owners[job.id] != nil { status = .included }
            else { status = .counted }
            return Entry(job: job, status: status)
        }
    }
}

struct UsageTotals {
    let missing: Int
    let unresolved: Int
    let included: Int
    let usage: Usage?

    init(_ entries: [UsageLedger.Entry]) {
        missing = entries.filter { $0.status == .missing }.count
        unresolved = entries.filter { $0.status == .unresolved }.count
        included = entries.filter { $0.status == .included }.count
        let amounts = entries.compactMap(\.amount)
        guard !amounts.isEmpty else { usage = nil; return }
        func sum(_ key: KeyPath<Usage, Int?>) -> Int? {
            let values = amounts.compactMap { $0[keyPath: key] }
            return values.count == amounts.count ? values.reduce(0, +) : nil
        }
        usage = Usage(input: amounts.reduce(0) { $0 + $1.input }, output: amounts.reduce(0) { $0 + $1.output },
                      cached: sum(\.cached), cacheWrite: sum(\.cacheWrite), thinking: sum(\.thinking))
    }
}
