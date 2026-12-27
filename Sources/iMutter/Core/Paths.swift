import Foundation

/// Where iMutter keeps its files. Everything stays on this Mac.
enum Paths {
    static let root = make(URL.applicationSupportDirectory.appending(path: "iMutter"))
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
