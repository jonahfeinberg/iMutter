import Foundation

/// Where iMutter keeps its files. Everything stays on this Mac.
enum Paths {
    static let root = make(pretend("IMUTTER_HOME").map { URL(filePath: $0) } ?? URL.applicationSupportDirectory.appending(path: "iMutter"))

    /// Copies of the app made for testing can use other places. The real one only does for the check that clicks around in a test window.
    static func pretend(_ name: String) -> String? { Bundle.main.bundleIdentifier?.hasSuffix(".test") == true || (name == "IMUTTER_HOME" && CommandLine.arguments.dropFirst().starts(with: ["--check", "act"])) ? ProcessInfo.processInfo.environment[name] : nil }
    static let models = make(root.appending(path: "Models"))
    static let plugins = make(root.appending(path: "Plugins"))
    static let speech = models.appending(path: "Speech/parakeet-tdt-0.6b-v2")
    static let voice = models.appending(path: "Voice")
    static let language = make(models.appending(path: "Language"))
    static let gemma = language.appending(path: "gemma-4-E4B_q4_0-it.gguf")
    static let history = root.appending(path: "history.json")
    static let unfinished = root.appending(path: "unfinished.txt")
    static let mistakes = root.appending(path: "mistakes.txt")

    private static func make(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
