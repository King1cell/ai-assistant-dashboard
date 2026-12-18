import Foundation

enum EgoSession {
    // The executable receives a validated service URL and an exact local profile name only.
    static func openMuse(_ url: URL, profile: String, folder: URL) throws -> Bool {
        guard let executable = LocalTool.egoBrowser, !profile.isEmpty, profile.utf8.count <= 256,
              url.absoluteString.utf8.count <= 2048,
              Identity(address: url.absoluteString).destination(for: .muse) == url else { return false }
        let parameters = try JSONEncoder().encode([profile, url.absoluteString])
        let script = """
        const [profile, url] = \(String(decoding: parameters, as: UTF8.self))
        const matches = (await profiles()).filter(p => p.name === profile)
        if (matches.length !== 1) throw Error("Profile unavailable")
        const task = await createTaskSpace("Muse · \(UUID().uuidString.prefix(8))", {profileId:matches[0].id})
        const page = task.page("p1")
        await page.goto(url)
        // Wait for the conversation header when signed in. A sign-in view is still a usable page.
        await page.waitForFunction(() => document.querySelector('button[aria-label="아바타 옵션"],input[type="tel"],input[type="email"]') !== null ||
            document.title.includes("—"), undefined, {timeout: 5500}).catch(() => {})

        await task.finish({keep:["p1"]})
        console.log("OPENED_MUSE")
        """
        let process = LocalTool.process(executable, ["nodejs"], folder: folder)
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        // ego-browser emits script output on stderr in some versions.
        process.standardOutput = output
        process.standardError = output
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 35) {
            if process.isRunning { process.terminate() }
        }
        try input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
        try input.fileHandleForWriting.close()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return process.terminationStatus == 0 &&
            String(decoding: data, as: UTF8.self).split(separator: "\n").contains("OPENED_MUSE")
    }
}
