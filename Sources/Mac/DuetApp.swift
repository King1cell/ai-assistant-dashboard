import AppKit
import Security

// Duet is a separate app from Claude Code. This link never reads an account or a conversation.
struct DuetApp {
    static let identifier = "com.anthropic.aibo.macOS"
    let url: URL
    let version: String
    let draftService: String?

    @MainActor static func installed() -> Self? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
              let bundle = Bundle(url: url), bundle.bundleIdentifier == identifier else { return nil }
        let services = bundle.object(forInfoDictionaryKey: "NSServices") as? [[String: Any]]
        let service = services?.first { entry in
            entry["NSMessage"] as? String == "newMessageWithSelection" &&
            (entry["NSSendTypes"] as? [String])?.contains("public.utf8-plain-text") == true
        }
        let name = (service?["NSMenuItem"] as? [String: String])?["default"]
        return Self(url: url, version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                    draftService: name)
    }

    static func signedByAnthropic(_ url: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let rule = "anchor apple generic and identifier \"\(Self.identifier)\" and certificate leaf[subject.OU] = \"Q6L2SF6YDW\""
        let flags = SecCSFlags(rawValue: 0)
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    @MainActor func open(activate: Bool = true) async -> Bool {
        guard await Task.detached(priority: .userInitiated, operation: { Self.signedByAnthropic(url) }).value else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activate
        config.hides = !activate
        config.addsToRecentItems = false
        guard let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: config) else { return false }
        return app.bundleIdentifier == Self.identifier && app.bundleURL?.standardizedFileURL == url.standardizedFileURL
    }

    // A successful macOS service invocation only opens the draft. The user confirms delivery separately.
    @MainActor func prepare(_ text: String) async -> Bool {
        guard let draftService, !text.isEmpty, await open() else { return false }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        guard board.setString(text, forType: .string) else { return false }
        return NSPerformService(draftService, board)
    }
}
