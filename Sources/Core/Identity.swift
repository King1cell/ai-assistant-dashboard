import Foundation

struct Identity: Codable, Equatable {
    var name = ""
    var avatar: Data?
    var instructions = ""
    var address = ""

    func destination(for assistant: Assistant) -> URL? {
        let home: String
        let hosts: [String]
        switch assistant {
        case .dots: home = "https://chatgpt.com/dots"; hosts = ["chatgpt.com"]
        case .muse: home = "https://muse.ai/"; hosts = ["muse.ai", "www.muse.ai"]
        case .duet: home = "https://claude.ai/"; hosts = ["claude.ai"]
        default: return nil
        }
        guard let url = URL(string: address.isEmpty ? home : address),
              url.scheme == "https", hosts.contains(url.host?.lowercased() ?? ""),
              url.user == nil, url.password == nil, url.port == nil, url.query == nil,
              url.fragment == nil else { return nil }
        if assistant == .dots, url.path != "/dots" && !url.path.hasPrefix("/dots/") { return nil }
        return url
    }
}
