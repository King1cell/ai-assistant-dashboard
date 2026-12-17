import Foundation

@MainActor protocol CodexTransport {
    func initialize() async throws
    func request(_ method: String, _ params: Object) async throws -> Object
    func write(_ frame: Object) throws
    func event() async throws -> Object
    func close()
}

// A single consumer reads JSON lines in order. Notifications can precede the RPC reply.
@MainActor final class RPC: CodexTransport {
    private let process: Process
    private let writer = Pipe()
    private var iterator: AsyncThrowingStream<Data, Error>.Iterator
    private var sequence = 0
    private var pending = [Object]()
    private var timeout: Task<Void, Never>?

    init(folder: URL) throws {
        guard let executable = LocalTool.codex else { throw DashboardError.connection }
        let p = LocalTool.process(executable, ["app-server", "--listen", "stdio://"], folder: folder)
        let output = Pipe()
        p.standardInput = writer
        p.standardOutput = output
        process = p
        try p.run()
        iterator = AsyncThrowingStream<Data, Error> { stream in
            DispatchQueue.global(qos: .userInitiated).async {
                let file = output.fileHandleForReading
                var bytes = Data()
                while true {
                    let block = file.availableData
                    if block.isEmpty { break }
                    bytes.append(block)
                    while let end = bytes.firstIndex(of: 10) {
                        stream.yield(Data(bytes[..<end]))
                        bytes = bytes[(end + 1)...]
                    }
                    if bytes.count > 32 * 1024 * 1024 { break }
                }
                stream.finish()
            }
        }.makeAsyncIterator()
    }

    func close() {
        timeout?.cancel()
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
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(35)) } catch { return }
            self?.close()
        }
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
