import Foundation

struct SocialPost: Hashable, Identifiable {
    let url: URL
    var id: URL { url }
    var reel: Bool { url.path.hasPrefix("/reel/") }
    var instagram: Bool { url.host == "www.instagram.com" }

    // Build destinations from a recognized post ID. Never open arbitrary message URLs.
    static func collect(_ texts: [String]) -> [SocialPost] {
        var seen = Set<URL>()
        var posts: [SocialPost] = []
        let pattern = #/https:\/\/(?:www\.|m\.)?(?:instagram\.com\/(p|reels?)\/([a-zA-Z0-9_-]+)|threads\.(?:com|net)\/@([a-zA-Z0-9._]+)\/post\/([a-zA-Z0-9_-]+))(?=[\/?#\s)\]>,]|$)/#
        for text in texts {
            for match in text.matches(of: pattern) {
                let path: String
                if let kind = match.1, let code = match.2 {
                    path = "www.instagram.com/\(kind == "p" ? "p" : "reel")/\(code)/"
                } else if let account = match.3, let code = match.4 {
                    path = "www.threads.com/@\(account)/post/\(code)"
                } else { continue }
                guard let url = URL(string: "https://" + path), seen.insert(url).inserted else { continue }
                posts.append(SocialPost(url: url))
            }
        }
        return posts
    }
}
