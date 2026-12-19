import AppKit
import Security

// Duet is a separate app from Claude Code. This link never reads an account or a conversation.
struct DuetApp {
    static let identifier = "com.anthropic.aibo.macOS"
    let url: URL
    let version: String

    @MainActor static func installed() -> Self? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
              let bundle = Bundle(url: url), bundle.bundleIdentifier == identifier else { return nil }
        return Self(url: url, version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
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

}
