import Foundation
import CryptoKit

// Recognise the session logger by its SDK entry point, prompt header and transcript reference.
struct Auxiliary: Codable, Equatable {
    let source: Assistant
    let parent: String
    private var responses: [String: Usage] = [:]
    private var incomplete = false
    var count: Int { responses.count }

    init?(firstMessage: String) {
        let header = firstMessage.prefix(1024)
        guard header.hasPrefix("너는 작업 일지 기록 담당이다."),
              header.contains("옵시디언에 기록"), header.contains("대화록 파일"),
              let file = header.split(separator: "\n").first(where: { $0.hasSuffix(".jsonl") }),
              let id = UUID(uuidString: String(file.dropLast(6).suffix(36))) else { return nil }
        if file.contains("/.codex/sessions/") { source = .codex }
        else if file.contains("/.claude/projects/") { source = .claude }
        else { return nil }
        parent = id.uuidString.lowercased()
    }

    mutating func record(_ usage: Usage, id: String?) {
        guard let id, !id.isEmpty else { incomplete = true; return }
        let key = Data(SHA256.hash(data: Data(id.utf8))).base64EncodedString()
        responses[key] = usage
    }

    var usage: Usage? {
        guard count > 0, !incomplete else { return nil }
        func sum(_ key: KeyPath<Usage, Int?>) -> Int? {
            let values = responses.values.compactMap { $0[keyPath: key] }
            return values.count == count ? values.reduce(0, +) : nil
        }
        return Usage(input: responses.values.reduce(0) { $0 + $1.input },
                     output: responses.values.reduce(0) { $0 + $1.output },
                     cached: sum(\.cached), cacheWrite: sum(\.cacheWrite))
    }
}
