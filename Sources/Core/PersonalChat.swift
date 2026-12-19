import Foundation
import CryptoKit

enum WebDelivery: String, Codable {
    case connecting, blocked, unconfirmed, received
}

struct WebDestination: Codable, Equatable {
    enum Service: String, Codable { case muse, dots, duet }
    let service: Service
    let address: String
    let profile: String?

    func fingerprint(for text: String) -> String {
        let words = text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace)
        let value = [address, profile ?? "", words.joined(separator: " ")].joined(separator: "\u{0}")
        return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    init?(_ agent: Assistant, identity: Identity) {
        guard let url = identity.destination(for: agent),
              url.absoluteString.utf8.count <= 2048, (identity.browserProfile?.utf8.count ?? 0) <= 256 else { return nil }
        let path = url.path
        switch agent {
        case .muse:
            guard identity.browserProfile != nil, path.isEmpty || path == "/" ||
                path.wholeMatch(of: #/\/thread\/[a-zA-Z0-9_-]+/#) != nil else { return nil }
            service = .muse
        case .dots:
            guard path.wholeMatch(of: #/\/dots\/[a-zA-Z0-9_~-]+/#) != nil else { return nil }
            service = .dots
        case .duet:
            guard path.wholeMatch(of: #/\/chat\/[a-zA-Z0-9_-]+/#) != nil else { return nil }
            service = .duet
        default: return nil
        }
        address = url.absoluteString
        profile = identity.browserProfile
    }
}

struct WebMessage: Codable, Equatable {
    let id: String
    let text: String
    let author: String
}

struct WebReceipt: Decodable {
    enum Status: String, Decodable { case blocked, uncertain, received, read }
    let status: Status
    var answer: String?
    var messages: [WebMessage]?
    var posts: [String]?
    var profile: RemoteProfile?
    var confirmation: DotConfirmation?
    var messageIDs: [String]?
}

struct DotConfirmation: Decodable {
    let id: String
    let questionTime: Double
    let replyTime: Double
}

extension EgoSession {
    private struct Request: Encodable {
        let task: String
        let destination: WebDestination
        let text: String?
        let source: String?
        let after: String?
        var profilePath: String?
    }

    // The script and its JSON input travel through stdin. No shell, clipboard or auth export.
    static func converse(_ destination: WebDestination, text: String? = nil, source: String? = nil,
                         after: String? = nil, folder: URL) async -> WebReceipt {
        guard (text == nil) != (source == nil), text == nil || destination.service != .duet,
              (text?.utf8.count ?? 0) <= 196608 else { return WebReceipt(status: .blocked) }
        let request = Request(task: "Dashboard-" + UUID().uuidString, destination: destination,
                              text: text, source: source, after: after)
        return await execute(request, script: "PersonalChat", folder: folder)
    }

    static func profile(_ destination: WebDestination, after: String?, folder: URL) async throws -> (RemoteProfile, Data?) {
        guard destination.service != .duet else { throw DashboardError.blocked }
        let path = folder.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let request = Request(task: "Dashboard-" + UUID().uuidString, destination: destination,
                              text: nil, source: nil, after: after, profilePath: path.path)
        let result = await execute(request, script: "PersonalProfile", folder: folder)
        guard result.status == .read, let profile = result.profile else { throw DashboardError.connection }
        if profile.digest == after { return (profile, nil) }
        let media = try Data(contentsOf: path)
        guard media.count <= 8_388_608, !media.isEmpty,
              SHA256.hash(data: media).map({ String(format: "%02x", $0) }).joined() == profile.digest
        else { throw DashboardError.attachment }
        return (profile, media)
    }

    private static func execute(_ request: Request, script name: String, folder: URL) async -> WebReceipt {
        guard let executable = LocalTool.egoBrowser else { return WebReceipt(status: .blocked) }
        let resource: URL
        if let binary = Bundle.main.executableURL, binary.lastPathComponent == "dashboard" {
            resource = binary.resolvingSymlinksInPath().deletingLastPathComponent()
                .appendingPathComponent("Moa.app/Contents/Resources/\(name).mjs")
        } else if let bundled = Bundle.main.url(forResource: name, withExtension: "mjs") {
            resource = bundled
        } else { return WebReceipt(status: .blocked) }
        return await Task.detached(priority: .userInitiated) {
            guard let js = try? String(contentsOf: resource, encoding: .utf8),
                  let input = try? JSONEncoder().encode(request) else { return WebReceipt(status: .blocked) }
            let script = "const input = JSON.parse(Buffer.from('\(input.base64EncodedString())','base64').toString());\n" + js
            let receipt = (try? Self.run(executable, script: script, folder: folder, timeout: 125))
                .flatMap { body -> WebReceipt? in
                    guard let line = body.split(separator: "\n").last(where: { $0.hasPrefix("DASHBOARD_RESULT ") }),
                          let bytes = Data(base64Encoded: String(line.dropFirst("DASHBOARD_RESULT ".count))) else { return nil }
                    return try? JSONDecoder().decode(WebReceipt.self, from: bytes)
                }
            let finish = """
            const name = "\(request.task)"
            const active = (await listTaskSpaces()).find(s=>s.name===name)
            if (active?.ownership==="agent") {
                const task = await useTaskSpace(name)
                await task.finish({keep:[]})
            }
            """
            _ = try? Self.run(executable, script: finish, folder: folder, timeout: 12)
            return receipt ?? WebReceipt(status: .uncertain)
        }.value
    }
}

extension Job {
    var countsAsSubmission: Bool {
        if let webDelivery { return webDelivery != .blocked }
        return !assistant.personal && stage != .requested && !(stage == .stopped && profile == nil)
    }

    mutating func applyWebReceipt(_ receipt: WebReceipt) {
        updated = Date()
        switch receipt.status {
        case .received where receipt.answer?.isEmpty == false:
            result = receipt.answer
            stage = .finished
            webDelivery = .received
        case .blocked:
            stage = .failed
            webDelivery = .blocked
        default:
            stage = .uncertain
            webDelivery = .unconfirmed
        }
    }
}
