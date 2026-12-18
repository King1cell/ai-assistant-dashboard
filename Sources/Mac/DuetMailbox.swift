import AppKit
import ApplicationServices

// Only read the named pop-out channel in signed Duet. No input events or screen capture.
enum DuetMailbox {
    typealias Issue = DuetMailLink.Issue

    static var hasAccess: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        if !AXIsProcessTrusted() {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
    }

    @MainActor static func read(_ link: DuetMailLink) async throws -> [DuetMail] {
        guard AXIsProcessTrusted() else { throw Issue.permission }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: DuetApp.identifier)
        guard running.count == 1, let app = running.first, let url = app.bundleURL,
              !link.channel.isEmpty, !link.tag.isEmpty else { throw Issue.app }
        let pid = app.processIdentifier
        return try await Task.detached(priority: .utility) {
            guard DuetApp.signedByAnthropic(url) else { throw Issue.app }
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 2)
            let windows = elements(root, kAXWindowsAttribute).filter {
                string($0, kAXTitleAttribute) == link.channel && string($0, kAXIdentifierAttribute) != "main"
            }
            guard windows.count == 1, let window = windows.first,
                  let list = collection(in: window, depth: 5) else { throw Issue.window }
            var entries = [DuetMail]()
            let rows = elements(list, kAXChildrenAttribute)
            guard !rows.isEmpty else { throw Issue.window }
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
