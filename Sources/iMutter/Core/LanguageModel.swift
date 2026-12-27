import Foundation

/// Runs the language model in a private llama.cpp server that only this app can talk to.
actor LanguageModel {
    static let shared = LanguageModel()
    struct Trouble: LocalizedError { let errorDescription: String? }

    private var process: Process?
    private var lifeline: Pipe?
    private var address: URL?
    private var key = ""
    private var starting: Task<Void, Error>?
    private var lastUse = Date()

    static var isDownloaded: Bool { FileManager.default.fileExists(atPath: Paths.gemma.path) }
    var isLoaded: Bool { process?.isRunning == true && address != nil }

    /// The copy inside the app, or Homebrew's.
    private static var program: String? {
        [Bundle.main.resourceURL?.appending(path: "llama/llama-server").path, "/opt/homebrew/bin/llama-server", "/usr/local/bin/llama-server"]
            .compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func load() async throws {
        if isLoaded { return }
        if let starting { return try await starting.value }
        let task = Task { try await start() }
        starting = task
        defer { starting = nil }
        try await task.value
    }

    private func start() async throws {
        guard Self.isDownloaded else { throw Trouble(errorDescription: "The language model isn’t downloaded yet.") }
        guard let program = Self.program else { throw Trouble(errorDescription: "The model runner is missing from this copy of iMutter.") }
        let port = try Self.freePort(), url = URL(string: "http://127.0.0.1:\(port)")!
        let process = Process(), pipe = Pipe()
        key = UUID().uuidString
        // The shell holds our pipe. If this app quits or crashes, the pipe closes and the server goes too.
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", #""$@" </dev/null & server=$!; cat >/dev/null; kill $server"#, "sh", program,
                             "-m", Paths.gemma.path, "--host", "127.0.0.1", "--port", "\(port)", "-ngl", "99", "-fa", "on", "-c", "8192", "-np", "1",
                             "--jinja", "--reasoning-budget", "0", "--no-webui"] + Self.extras
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "LLAMA_API_KEY": key]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        self.process = process
        lifeline = pipe
        for _ in 0..<600 {
            guard process.isRunning else { break }
            if let (_, response) = try? await URLSession.shared.data(from: url.appending(path: "health")), (response as? HTTPURLResponse)?.statusCode == 200 {
                address = url
                lastUse = Date()
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        unload()
        throw Trouble(errorDescription: "The language model didn’t start.")
    }

    private static var extras: [String] {
        ProcessInfo.processInfo.environment["IMUTTER_LLAMA"].map { $0.split(separator: " ").map(String.init) } ?? ["--spec-type", "ngram-simple"]
    }

    func unload() {
        try? lifeline?.fileHandleForWriting.close()
        lifeline = nil
        process = nil
        address = nil
    }

    func unload(ifIdleFor seconds: TimeInterval) { if isLoaded, Date().timeIntervalSince(lastUse) > seconds { unload() } }

    func ask(_ messages: [[String: String]], longest: Int) async throws -> String {
        try await load()
        guard let address else { throw Trouble(errorDescription: "The language model isn’t running.") }
        lastUse = Date()
        var request = URLRequest(url: address.appending(path: "v1/chat/completions"), timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "messages": messages, "temperature": 0, "max_tokens": longest, "cache_prompt": true, "chat_template_kwargs": ["enable_thinking": false],
        ] as [String: Any])
        let (data, response) = try await URLSession.shared.data(for: request)
        lastUse = Date()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choice = (json["choices"] as? [[String: Any]])?.first,
              let text = (choice["message"] as? [String: Any])?["content"] as? String else { throw Trouble(errorDescription: "The language model gave no answer.") }
        guard choice["finish_reason"] as? String != "length" else { throw Trouble(errorDescription: "The answer ran too long.") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func freePort() throws -> UInt16 {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(s) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, length) == 0 && getsockname(s, $0, &length) == 0 } }
        guard ok else { throw Trouble(errorDescription: "No free port for the language model.") }
        return UInt16(bigEndian: a.sin_port)
    }
}
