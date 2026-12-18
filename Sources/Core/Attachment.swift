import Foundation

struct Attachment {
    let name: String
    let text: String

    init(_ url: URL, in project: String) throws {
        let path = url.resolvingSymlinksInPath().standardizedFileURL
        let root = URL(fileURLWithPath: project).resolvingSymlinksInPath().standardizedFileURL
        let relative = path.pathComponents.dropFirst(root.pathComponents.count)
        guard path.pathComponents.starts(with: root.pathComponents),
              !relative.isEmpty, !relative.contains(where: { $0.hasPrefix(".") }),
              ["md", "txt", "markdown"].contains(path.pathExtension.lowercased()),
              try path.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw DashboardError.attachment }
        let handle = try FileHandle(forReadingFrom: path)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 65537), !data.isEmpty, data.count <= 65536,
              let value = String(data: data, encoding: .utf8), !value.contains("\0") else { throw DashboardError.attachment }
        name = path.lastPathComponent
        text = value
    }
}

struct Draft {
    var assistant = Assistant.codex
    var automatic = true
    var choice: ModelChoice?
    var collaborate = false
    var freshSession = false
    var request = ""
    var attachment: Attachment?
    var payload: String { request + (attachment.map { "\n\n" + $0.text } ?? "") }
    var valid: Bool {
        !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && request.utf8.count <= 32768
    }
}
