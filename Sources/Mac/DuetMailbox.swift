import AppKit
import ApplicationServices

// Read only the configured pop-out in signed Duet. Restore it via the exact sidebar item.
enum DuetMailbox {
    typealias Issue = DuetMailLink.Issue

    static var backgroundEnabled: Bool {
        guard let id = Bundle.main.bundleIdentifier, let executable = Bundle.main.executableURL else { return false }
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(id).duet-mail.plist")
        guard let data = try? Data(contentsOf: file),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String] else { return false }
        if args == [executable.path, "--check-duet-mail"] { return true }
        // An existing login item may still use the old bundle name in this installation.
        let legacy = Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("AI Assistant Dashboard.app/Contents/MacOS/Dashboard")
        return args == [legacy.path, "--check-duet-mail"] &&
            legacy.resolvingSymlinksInPath().path == executable.resolvingSymlinksInPath().path
    }

    static var hasAccess: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        if !AXIsProcessTrusted() {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
    }

    @MainActor static func read(_ link: DuetMailLink, restore: Bool = false) async throws -> [DuetMail] {
        guard AXIsProcessTrusted() else { throw Issue.permission }
        let launching = NSRunningApplication.runningApplications(withBundleIdentifier: DuetApp.identifier).isEmpty
        if restore && launching {
            guard let duet = DuetApp.installed(), await duet.open(activate: false) else { throw Issue.app }
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: DuetApp.identifier)
        guard running.count == 1, let app = running.first, let url = app.bundleURL,
              !link.channel.isEmpty, !link.tag.isEmpty else { throw Issue.app }
        let pid = app.processIdentifier
        return try await Task.detached(priority: .utility) {
            guard DuetApp.signedByAnthropic(url) else { throw Issue.app }
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 2)
            let rows = try await messages(root, channel: link.channel, restore: restore, launching: launching)
            var entries = [DuetMail]()
            for row in rows where string(row, kAXRoleAttribute) == kAXStaticTextRole &&
                string(row, kAXDescriptionAttribute).hasPrefix("Claude,") {
                let value = string(row, kAXValueAttribute)
                for line in value.components(separatedBy: .newlines) {
                    let text = line.trimmingCharacters(in: .whitespaces)
                    guard text.hasPrefix(link.tag + "|") else { continue }
                    guard let entry = DuetMail(line: text, tag: link.tag) else { throw Issue.format }
                    entries.append(entry)
                }
            }
            return entries
        }.value
    }

    private static func messages(_ root: AXUIElement, channel: String, restore: Bool,
                                 launching: Bool) async throws -> [AXUIElement] {
        var requested = false
        for attempt in 0..<(restore ? 40 : 1) {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(400)) }
            let windows = elements(root, kAXWindowsAttribute)
            let targets = windows.filter {
                string($0, kAXTitleAttribute) == channel && string($0, kAXIdentifierAttribute) != "main"
            }
            // Duet can restore the last pop-out after the sidebar appears.
            guard targets.count <= 1 else { continue }
            if let window = targets.first {
                guard let list = collection(in: window, depth: 5) else { continue }
                let rows = elements(list, kAXChildrenAttribute)
                guard rows.contains(where: { string($0, kAXDescriptionAttribute).hasPrefix("Claude,") }) else { continue }
                if requested {
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                }
                return rows
            }
            guard restore, !requested, !launching || attempt >= 8,
                  let main = windows.first(where: { string($0, kAXIdentifierAttribute) == "main" }),
                  let sidebar = sidebar(in: main, depth: 6) else { continue }
            // The secondary action opens a separate window without selecting a different conversation.
            let matches = elements(sidebar, kAXRowsAttribute).flatMap { elements($0, kAXChildrenAttribute) }
                .flatMap { elements($0, kAXChildrenAttribute) }
                .filter { string($0, kAXRoleAttribute) == kAXStaticTextRole && string($0, kAXValueAttribute) == channel }
            guard matches.count == 1, let target = matches.first else { continue }
            var names: CFArray?
            guard AXUIElementCopyActionNames(target, &names) == .success,
                  let actions = names as? [String],
                  let action = actions.first(where: {
                      let label = $0.components(separatedBy: "\n")[0]
                      return ["Name:새 창에서 열기", "Name:Open in New Window"].contains(label)
                  }) else { continue }
            // A timed-out accessibility request may still open the window. Never press twice.
            requested = true
            _ = AXUIElementPerformAction(target, action as CFString)
        }
        throw Issue.window
    }

    private static func sidebar(in node: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth > 0 else { return nil }
        for child in elements(node, kAXChildrenAttribute) {
            let role = string(child, kAXRoleAttribute)
            if role == kAXOutlineRole && ["사이드바", "Sidebar"].contains(string(child, kAXDescriptionAttribute)) {
                return child
            }
            guard role != kAXOutlineRole, string(child, kAXIdentifierAttribute) != "chat-collection-view" else { continue }
            if let result = sidebar(in: child, depth: depth - 1) { return result }
        }
        return nil
    }

    private static func collection(in node: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth > 0 else { return nil }
        for child in elements(node, kAXChildrenAttribute) {
            if string(child, kAXIdentifierAttribute) == "chat-collection-view" { return child }
            if let found = collection(in: child, depth: depth - 1) { return found }
        }
        return nil
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func string(_ element: AXUIElement, _ key: String) -> String {
        (attribute(element, key) as? String)?.precomposedStringWithCanonicalMapping ?? ""
    }

    private static func elements(_ element: AXUIElement, _ key: String) -> [AXUIElement] {
        attribute(element, key) as? [AXUIElement] ?? []
    }
}
