import Foundation

/// Small add-ons. Each is a folder with a `plugin.json` and a script. The script gets the finished text on its
/// standard input and prints the text to use instead. Plugins stay off until the person turns them on.
struct Plugin: Identifiable, Hashable {
    struct Info: Codable, Hashable {
        var name: String
        var about: String?
        /// Only run when the text matches this pattern. Runs every time without one.
        var when: String?
        var run: String
    }
    let folder: URL, info: Info
    var id: String { folder.lastPathComponent }

    static func all() -> [Plugin] {
        ((try? FileManager.default.contentsOfDirectory(at: Paths.plugins, includingPropertiesForKeys: nil)) ?? []).compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "plugin.json")), let info = try? JSONDecoder().decode(Info.self, from: data), !info.run.contains("/") else { return nil }
            return Plugin(folder: folder, info: info)
        }.sorted { $0.info.name < $1.info.name }
    }

    static func apply(_ text: String, on: [String]) async -> String {
        var text = text
        for plugin in all() where on.contains(plugin.id) {
            if let when = plugin.info.when, !Phrase.matches(when, text) { continue }
            if let new = await plugin.run(text) { text = new }
        }
        return text
    }

    /// Gives up after three seconds, so a stuck script can't hold up typing.
    private func run(_ text: String) async -> String? {
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                let process = Process(), input = Pipe(), output = Pipe()
                process.executableURL = folder.appending(path: info.run)
                process.currentDirectoryURL = folder
                process.standardInput = input
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return done.resume(returning: nil) }
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { process.terminate() } }
                try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
                try? input.fileHandleForWriting.close()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                var new = String(data: data, encoding: .utf8)
                if new?.hasSuffix("\n") == true { new!.removeLast() }
                done.resume(returning: process.terminationStatus == 0 && new?.isEmpty == false ? new : nil)
            }
        }
    }
}
