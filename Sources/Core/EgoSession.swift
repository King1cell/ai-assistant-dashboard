import Foundation

enum EgoSession {
    static func run(_ executable: URL, script: String, folder: URL, timeout: Int) throws -> String {
        let process = LocalTool.process(executable, ["nodejs"], folder: folder)
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        // ego-browser emits script output on stderr in some versions.
        process.standardOutput = output
        process.standardError = output
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(timeout)) {
            if process.isRunning { process.terminate() }
        }
        defer { if process.isRunning { process.terminate() } }
        // Drain the combined stream while writing long messages to avoid pipe back pressure.
        DispatchQueue.global(qos: .userInitiated).async {
            defer { try? input.fileHandleForWriting.close() }
            try? input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
        }
        var data = Data()
        while let chunk = try output.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            guard data.count + chunk.count <= 4 * 1024 * 1024 else { throw DashboardError.noReply }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw DashboardError.connection }
        return String(decoding: data, as: UTF8.self)
    }
}
