import Foundation
import CryptoKit

extension Job {
    var needsCommandReceipt: Bool {
        !external && (assistant == .claude || assistant == .gemini) &&
        (stage == .uncertain || stage == .stopUnconfirmed) && messageDigest != nil && thread != nil
    }

    func matchesMessage(_ text: String) -> Bool {
        messageDigest == Data(SHA256.hash(data: Data(text.utf8)))
    }
}

extension ClaudeHistory {
    // Look only in this app's own named session. A prompt, including any attachments,
    // must match by both the SDK user-message UUID and its original content digest.
    func receipt(_ job: Job) throws -> Job? {
        guard job.assistant == .claude, !job.external, let thread = job.thread, UUID(uuidString: thread) != nil,
              let turn = job.turn, UUID(uuidString: turn) != nil, job.messageDigest != nil else { return nil }
        let slug = Self.slug(job.project)
        let folder = root.appendingPathComponent(slug)
        guard folder.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().appendingPathComponent(slug).path
        else { return nil }
        let file = folder.appendingPathComponent(thread + ".jsonl")
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        var buffer = Data()
        var matched = false
        while let bytes = try handle.read(upToCount: 65536), !bytes.isEmpty {
            try Task.checkCancellation()
            buffer.append(bytes)
            while let end = buffer.firstIndex(of: 10) {
                let line = buffer[..<end]
                buffer = buffer[(end + 1)...]
                guard let entry = try? JSONSerialization.jsonObject(with: line) as? Object else { return nil }
                guard entry.text("type") == "user" || entry.text("type") == "assistant",
                      entry["isSidechain"] as? Bool != true else { continue }
                guard entry.text("sessionId") == thread, entry.text("cwd") == job.project else { return nil }
                let message = entry.object("message")
                if !matched {
                    matched = entry.text("type") == "user" && entry.text("uuid") == turn &&
                        message.text("content").map(job.matchesMessage) == true
                    continue
                }
                var restored = job
                restored.updated = Date()
                let blocks = message.objects("content")
                if entry.text("type") == "user" {
                    if !blocks.isEmpty && blocks.allSatisfy({ $0.text("type") == "tool_result" }) { continue }
                    guard job.stopRequested == true, blocks.count == 1, blocks[0].text("type") == "text",
                          ["[Request interrupted by user]", "[Request interrupted by user for tool use]"]
                            .contains(blocks[0].text("text") ?? "") else { return nil }
                    restored.stage = .stopped
                    restored.result = nil
                    return restored
                }
                guard ["end_turn", "stop_sequence"].contains(message.text("stop_reason") ?? "") else { continue }
                let answer = blocks.filter { $0.text("type") == "text" }.compactMap { $0.text("text") }.joined(separator: "\n")
                guard !answer.isEmpty, entry["isApiErrorMessage"] as? Bool != true else { return nil }
                restored.model = message.text("model") ?? job.model
                restored.result = answer
                restored.stage = .finished
                return restored
            }
            guard buffer.count <= 4_194_304 else { return nil }
        }
        return nil
    }
}

extension Antigravity {
    // ACP history has message chunks, but no reliable terminal status. Require the
    // user to confirm the preview. Never attach the reply to an earlier identical prompt.
    static func preview(_ job: Job) async throws -> String? {
        guard job.needsCommandReceipt, job.assistant == .gemini, let session = job.thread,
              let number = job.promptOrdinal, let binary = LocalTool.antigravity else { return nil }
        let folder = URL(fileURLWithPath: job.project)
        let rpc = try RPC(process: LocalTool.process(binary, ["acp", "--stdio"], folder: folder))
        defer { rpc.close() }
        var count = 0
        var matched = false
        var messages: [String: String] = [:]
        _ = try await open(rpc, folder: folder, existing: session, expected: nil) { update in
            let text = update.object("content").text("text") ?? ""
            switch update.text("sessionUpdate") {
            case "user_message_chunk":
                count += 1
                matched = number == count && job.matchesMessage(text)
            case "agent_message_chunk" where matched:
                if let key = update.text("messageId") { messages[key, default: ""] += text }
            default: break
            }
        }
        guard messages.count == 1, let answer = messages.values.first, !answer.isEmpty else { return nil }
        return answer
    }
}
