import Foundation

enum EgoSession {
    // The executable receives a validated service URL and an exact local profile name only.
    static func open(_ url: URL, profile: String, folder: URL) throws -> Bool {
        guard let executable = LocalTool.egoBrowser, !profile.isEmpty, profile.utf8.count <= 256,
              url.absoluteString.utf8.count <= 2048,
              Assistant.allCases.contains(where: { Identity(address: url.absoluteString).destination(for: $0) == url }) ||
                SocialPost.collect([url.absoluteString]).first?.url == url else { return false }
        let parameters = try JSONEncoder().encode([profile, url.absoluteString])
        let script = """
        const [profile, url] = \(String(decoding: parameters, as: UTF8.self))
        const matches = (await profiles()).filter(p => p.name === profile)
        if (matches.length !== 1) throw Error("Profile unavailable")
        const task = await createTaskSpace("Assistant · \(UUID().uuidString.prefix(8))", {profileId:matches[0].id})
        const page = task.page("p1")
        await page.goto(url)
        // Wait for the conversation header when signed in. A sign-in view is still a usable page.
        await page.waitForFunction(() => document.querySelector('button[aria-label="아바타 옵션"],input[type="tel"],input[type="email"]') !== null ||
            document.title.includes("—"), undefined, {timeout: 5500}).catch(() => {})

        await task.finish({keep:["p1"]})
        console.log("OPENED_ASSISTANT")
        """
        return try run(executable, script: script, folder: folder, timeout: 35)
            .split(separator: "\n").contains("OPENED_ASSISTANT")
    }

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
