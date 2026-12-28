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
    private var warmFor: String?

    /// Macs with 8 GB have little to spare, so the model is unloaded sooner there.
    static let isSmallMac = ProcessInfo.processInfo.physicalMemory <= 8 << 30 || ProcessInfo.processInfo.environment["IMUTTER_SMALL"] != nil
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
        // See runner/lazy.c: it keeps 2.3 GB of the model out of memory.
        let lazy = Bundle.main.resourceURL.map { $0.appending(path: "llama/lazy.dylib").path } ?? ""
        let start = FileManager.default.fileExists(atPath: lazy) && ProcessInfo.processInfo.environment["IMUTTER_EAGER"] == nil ? #"DYLD_INSERT_LIBRARIES="$0" "# : ""
        process.arguments = ["-c", start + #""$@" </dev/null & server=$!; cat >/dev/null; kill $server"#, lazy, program,
                             "-m", Paths.gemma.path, "--host", "127.0.0.1", "--port", "\(port)", "-ngl", "99", "-fa", "on", "-c", "8192", "-ub", "256", "-cram", "256", "-np", "1",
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

    // Cleaned text is mostly the same words again, so guessing the next few from what was said makes answers twice as quick.
    private static var extras: [String] {
        ProcessInfo.processInfo.environment["IMUTTER_LLAMA"].map { $0.split(separator: " ").map(String.init) } ?? ["--spec-type", "ngram-simple", "--spec-ngram-simple-size-n", "1", "--spec-ngram-simple-size-m", "5"]
    }

    func unload() {
        try? lifeline?.fileHandleForWriting.close()
        lifeline = nil
        process = nil
        address = nil
        warmFor = nil
    }

    /// The model remembers one set of instructions at a time.
    func warmUp(_ prompt: [[String: String]], as kind: String = "clean") async throws {
        try await load()
        guard warmFor != kind else { return }
        warmFor = kind
        _ = try? await ask(prompt + [["role": "user", "content": "Hi."]], longest: 8)
    }

    /// Bytes of memory the model is using right now: its own, plus the parts of its file that are loaded.
    func memory() -> Int {
        guard isLoaded, let shell = process?.processIdentifier else { return 0 }
        var children = [pid_t](repeating: 0, count: 16), own = 0
        let count = Int(proc_listchildpids(shell, &children, Int32(children.count * MemoryLayout<pid_t>.size)))
        for pid in children.prefix(max(0, min(count, 16))) where pid > 0 { own += Self.footprint(pid) }
        // More of the file can be sitting in macOS's cache, right after downloading for example. That's given up the moment anything needs it.
        return own + min(Self.loadedPart(of: Paths.gemma), 2_850_000_000)
    }

    static func footprint(_ pid: pid_t) -> Int {
        var usage = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
        return ok == 0 ? Int(usage.ri_phys_footprint) : 0
    }

    private static func loadedPart(of url: URL) -> Int {
        let file = open(url.path, O_RDONLY)
        guard file >= 0 else { return 0 }
        defer { close(file) }
        let size = Int(lseek(file, 0, SEEK_END)), page = Int(getpagesize())
        guard size > 0, let map = mmap(nil, size, PROT_READ, MAP_SHARED, file, 0), map != MAP_FAILED else { return 0 }
        defer { munmap(map, size) }
        var pages = [CChar](repeating: 0, count: (size + page - 1) / page)
        guard mincore(map, size, &pages) == 0 else { return 0 }
        return pages.reduce(0) { $0 + Int($1 & 1) } * page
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
