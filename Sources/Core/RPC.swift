import Foundation

@MainActor protocol CodexTransport {
    func initialize() async throws
    func request(_ method: String, _ params: Object) async throws -> Object
    func write(_ frame: Object) throws
    func event() async throws -> Object
    func close()
    func setTimeout(_ seconds: Int)
}

// A single consumer reads JSON lines in order. Notifications can precede the RPC reply.
@MainActor final class RPC: CodexTransport {
    private let process: Process
    private let writer = Pipe()
    private let streamEnd: AsyncThrowingStream<Data, Error>.Continuation
    private var iterator: AsyncThrowingStream<Data, Error>.Iterator
    private var sequence = 0
    private var pending = [Object]()
    private var timeout: Task<Void, Never>?

    convenience init(folder: URL) throws {
        guard let executable = LocalTool.codex else { throw DashboardError.connection }
        let server = LocalTool.process(executable, ["app-server", "--listen", "stdio://"],
                                       folder: folder, skipObsidianSummary: true)
        try self.init(process: server)
    }

    init(process p: Process) throws {
        let output = Pipe()
        p.standardInput = writer
        p.standardOutput = output
        process = p
        try p.run()
        let (lines, stream) = AsyncThrowingStream<Data, Error>.makeStream()
        streamEnd = stream
        iterator = lines.makeAsyncIterator()
        DispatchQueue.global(qos: .userInitiated).async {
            let file = output.fileHandleForReading
            var bytes = Data()
            while true {
                let block = file.availableData
                if block.isEmpty { break }
                bytes.append(block)
                while let end = bytes.firstIndex(of: 10) {
                    if case .terminated = stream.yield(Data(bytes[..<end])) { return }
                    bytes = bytes[(end + 1)...]
                }
                if bytes.count > 32 * 1024 * 1024 { stream.finish(throwing: DashboardError.noReply); return }
            }
            stream.finish()
        }
    }

    func setTimeout(_ seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.close()
        }
    }

    func clearTimeout() { timeout?.cancel() }

    func close() {
        timeout?.cancel()
        streamEnd.finish(throwing: DashboardError.noReply)
        try? writer.fileHandleForWriting.close()
        let p = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if p.isRunning { p.terminate() } }
    }

    func initialize() async throws {
        _ = try await request("initialize", ["clientInfo": ["name": "assistant_dashboard", "version": "0.1"]])
        try write(["method": "initialized", "params": Object()])
    }

    func write(_ frame: Object) throws {
        var bytes = try JSONSerialization.data(withJSONObject: frame)
        bytes.append(10)
        try writer.fileHandleForWriting.write(contentsOf: bytes)
    }

    func request(_ method: String, _ params: Object) async throws -> Object {
        sequence += 1
        let id = sequence
        try write(["method": method, "params": params, "id": id])
        setTimeout(35)
        defer { timeout?.cancel() }
        while true {
            let frame = try await read()
            if frame["method"] == nil, frame["id"] as? Int == id {
                guard let result = frame["result"] as? Object else { throw DashboardError.noReply }
                return result
            }
            if frame["method"] != nil { pending.append(frame) }
        }
    }

    func event() async throws -> Object {
        if !pending.isEmpty { return pending.removeFirst() }
        return try await read()
    }

    private func read() async throws -> Object {
        var reader = iterator
        defer { iterator = reader }
        guard let data = try await reader.next(),
              let frame = try JSONSerialization.jsonObject(with: data) as? Object else { throw DashboardError.noReply }
        return frame
    }
}
