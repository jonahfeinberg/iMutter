import CryptoKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// Gets the sound out of a link. Plain files are just downloaded. Video sites need yt-dlp, a separate free program that's only fetched if the person says so.
@MainActor @Observable
final class Links {
    static let shared = Links()
    struct Trouble: LocalizedError { let errorDescription: String? }
    struct NeedsHelper: Error {}
    struct Got: Sendable { let file: URL, title: String, folder: URL }

    private static let folder = Paths.root.appending(path: "yt-dlp")
    private static let program = folder.appending(path: "yt-dlp_macos")
    private static let note = folder.appending(path: "version.txt")
    private static let releases = "https://github.com/yt-dlp/yt-dlp/releases/"
    /// iMutter's own copy.
    private(set) var ownsHelper = FileManager.default.isExecutableFile(atPath: Links.program.path)
    /// One the person already had, from Homebrew or somewhere like that.
    private static var installed: URL? { (["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"] + [".local/bin", "bin"].map { NSHomeDirectory() + "/" + $0 }).map { URL(filePath: $0 + "/yt-dlp") }.first { Paths.pretend("IMUTTER_ALONE") == nil && FileManager.default.isExecutableFile(atPath: $0.path) } }
    var hasHelper: Bool { ownsHelper || Self.installed != nil }
    private(set) var isGetting = false

    /// A link people can paste, with or without the https. Nil for anything that isn't on the internet.
    nonisolated static func read(_ typed: String) -> URL? { Command.address(typed.trimmingCharacters(in: .init(charactersIn: "<>\"“” \n\t"))) }

    /// Pages that are one video, on the sites people watch them on.
    nonisolated static func isVideo(_ page: URL) -> Bool {
        if let kind = UTType(filenameExtension: page.pathExtension), kind.conforms(to: .audiovisualContent) { return true }
        let place = (page.host() ?? "").replacingOccurrences(of: #"^(www|m|mobile|music)\."#, with: "", options: .regularExpression) + page.path() + (page.query().map { "?" + $0 } ?? "")
        return Phrase.matches(#"^(youtube\.com/(watch\?(.*&)?v=|shorts/.|live/.)|youtu\.be/.|vimeo\.com/(.*/)?\d{5,}|tiktok\.com/@[^/]+/video/|twitch\.tv/(videos/|[^/]+/clip/)|clips\.twitch\.tv/.|dailymotion\.com/video/|ted\.com/talks/.|loom\.com/share/|streamable\.com/.|instagram\.com/(.*/)?reels?/.|facebook\.com/(watch/?\?|reel/|.*/videos/)|fb\.watch/.|bilibili\.com/video/|podcasts\.apple\.com/.*[?&]i=)"#, place)
    }

    // MARK: Getting the sound

    func get(_ link: URL, progress: @escaping @MainActor (String, Double) -> Void) async throws -> Got {
        let folder = FileManager.default.temporaryDirectory.appending(path: "iMutter-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            if let got = try await plain(link, folder, progress) { return got }
            guard hasHelper else { throw NeedsHelper() }
            do { return try await helped(link, folder, progress) } catch let first as Trouble {
                // Someone's own yt-dlp may be too old. iMutter doesn't touch that one, and asks before getting another.
                guard ownsHelper else { if first.errorDescription == Self.explain("") { throw NeedsHelper() }; throw first }
                // Video sites change all the time, and a newer yt-dlp usually knows about it.
                progress("Checking for a newer yt-dlp", 0)
                guard try await fetchHelper(onlyIfNewer: true) else { throw first }
                return try await helped(link, folder, progress)
            }
        } catch { try? FileManager.default.removeItem(at: folder); throw error }
    }

    /// The link itself is a sound or video file.
    private func plain(_ link: URL, _ folder: URL, _ progress: @escaping @MainActor (String, Double) -> Void) async throws -> Got? {
        var ask = URLRequest(url: link, timeoutInterval: 20)
        ask.httpMethod = "HEAD"
        let named = UTType(filenameExtension: link.pathExtension).map { $0.conforms(to: .audiovisualContent) } ?? false
        let head = try? await URLSession.shared.data(for: ask).1 as? HTTPURLResponse
        guard named || ["audio/", "video/"].contains(where: { head?.mimeType?.hasPrefix($0) == true }), head?.mimeType?.contains("mpegurl") != true, link.pathExtension != "m3u8" else {
            if head == nil, !named, (try? await URLSession.shared.data(for: URLRequest(url: link, timeoutInterval: 20))) == nil { throw Trouble(errorDescription: "Couldn’t open that link. Check it, and your internet.") }
            return nil
        }
        progress("Downloading", 0)
        let (from, response): (URL, URLResponse)
        do { (from, response) = try await URLSession.shared.download(from: link, delegate: Watch { f in Task { @MainActor in progress("Downloading", f) } }) } catch is CancellationError { throw CancellationError() } catch { if Task.isCancelled { throw CancellationError() }; throw Trouble(errorDescription: "The download didn’t work. \(error.localizedDescription)") }
        guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { throw Trouble(errorDescription: "That link doesn’t work (error \((response as! HTTPURLResponse).statusCode)).") }
        // A page that only looks like a file.
        if response.mimeType?.hasPrefix("text/") == true { return nil }
        let end = named ? link.pathExtension : response.mimeType.flatMap { UTType(mimeType: $0)?.preferredFilenameExtension } ?? "mp4", file = folder.appending(path: "sound." + end)
        try FileManager.default.moveItem(at: from, to: file)
        return Got(file: file, title: link.lastPathComponent.removingPercentEncoding ?? link.lastPathComponent, folder: folder)
    }

    private final class Watch: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let tell: @Sendable (Double) -> Void
        private var seen: NSKeyValueObservation?
        init(_ tell: @escaping @Sendable (Double) -> Void) { self.tell = tell }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { let tell = tell; seen = task.progress.observe(\.fractionCompleted) { p, _ in tell(p.fractionCompleted) } }
    }

    private func helped(_ link: URL, _ folder: URL, _ progress: @escaping @MainActor (String, Double) -> Void) async throws -> Got {
        progress("Finding the sound", 0)
        let script = Bundle.main.executablePath ?? ""
        let arguments = ["--ignore-config", "--no-plugin-dirs", "--no-playlist", "--no-warnings", "--no-cache-dir", "--no-mtime", "--no-part", "--socket-timeout", "15", "--retries", "3", "--concurrent-fragments", "4",
                         // Small sound that macOS can read. Speech doesn't need more.
                         "-f", "ba[ext=m4a][abr>=40][abr<=80]/ba[ext=m4a]/ba[ext=mp3]/wa[acodec^=mp4a]/b[ext=mp4]/ba/b",
                         "--js-runtimes", "quickjs:" + script, "--print", "before_dl:TITLE %(title)s", "--no-simulate", "--progress", "--newline", "--progress-template", "download:PART %(progress._percent_str)s",
                         "-o", folder.appending(path: "sound.%(ext)s").path, "--", link.absoluteString]
        var title = link.host() ?? "Link"
        let problem = try await run(arguments, in: folder) { line in
            if line.hasPrefix("TITLE ") { title = String(line.dropFirst(6)) } else if line.hasPrefix("PART "), let f = Double(line.dropFirst(5).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "%")))) { progress("Downloading", f / 100) }
        }
        guard let file = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.first(where: { $0.lastPathComponent.hasPrefix("sound.") }), problem == nil else { throw Trouble(errorDescription: Self.explain(problem ?? "")) }
        return Got(file: file, title: title, folder: folder)
    }

    nonisolated static func explain(_ problem: String) -> String {
        let known: [(String, String)] = [("private video|members-only|join this channel", "That video is private."), ("sign in to confirm your age|age.restricted", "That video is only for signed-in adults, so iMutter can’t get it."), ("not a bot|too many requests|429", "The site is blocking downloads right now. Try again later."), ("live event|is live|premieres in", "That video is live or hasn’t started yet."), ("unsupported url|no video|no media", "There’s no video iMutter can find on that page."),
                            ("log ?in|sign ?in|cookies|password", "You need to be signed in to see that video, so iMutter can’t get it."), ("drm", "That video is copy-protected."), ("unavailable|removed|not exist|404", "That video isn’t there any more."), ("getaddrinfo|resolve|timed out|network|connection", "The internet connection didn’t work. Try again.")]
        for (sign, why) in known where Phrase.matches(sign, problem) { return why }
        return "Couldn’t get the sound from that link."
    }

    /// Runs yt-dlp, and gives back its last complaint if it failed.
    private func run(_ arguments: [String], in folder: URL, line: @escaping @MainActor (String) -> Void) async throws -> String? {
        let p = Process(), out = Pipe(), bad = Pipe()
        p.executableURL = ownsHelper ? Self.program : Self.installed ?? Self.program
        p.arguments = arguments
        p.currentDirectoryURL = folder
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": folder.path, "TMPDIR": folder.path, "LANG": "en_US.UTF-8", "PYTHONUNBUFFERED": "1", JavaScript.sign: "1"]
        (p.standardOutput, p.standardError, p.standardInput) = (out, bad, FileHandle.nullDevice)
        do { try p.run() } catch { throw Trouble(errorDescription: "yt-dlp didn’t start. Remove it in Settings and get it again.") }
        return try await withTaskCancellationHandler {
            async let complaint = Task.detached { String(decoding: bad.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }.value
            for try await text in out.fileHandleForReading.bytes.lines { line(text) }
            let said = await complaint
            await Task.detached { p.waitUntilExit() }.value
            try Task.checkCancellation()
            if p.terminationStatus == 0 { return nil }
            let lines: [Substring] = said.split(separator: "\n")
            return lines.last(where: { $0.contains("ERROR") }).map { String($0) } ?? "error"
        } onCancel: { if p.isRunning { p.terminate() } }
    }

    // MARK: The helper

    /// Gets yt-dlp from its own GitHub page and checks it. True if something new was installed.
    @discardableResult
    func fetchHelper(onlyIfNewer: Bool = false, progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws -> Bool {
        guard !isGetting else { return false }
        isGetting = true
        defer { isGetting = false }
        do {
            // The newest version's page has its number in the address.
            guard let page = try await URLSession.shared.data(from: URL(string: Self.releases + "latest")!).1.url, let version = page.pathComponents.last, Phrase.matches(#"^[\d.]{8,20}$"#, version) else { throw Trouble(errorDescription: "GitHub isn’t answering. Try again later.") }
            if onlyIfNewer, (try? String(contentsOf: Self.note, encoding: .utf8)) == version { return false }
            let base = Self.releases + "download/\(version)/", name = "yt-dlp_macos.zip"
            let sums = String(decoding: try await URLSession.shared.data(from: URL(string: base + "SHA2-256SUMS")!).0, as: UTF8.self)
            let row: [Substring] = sums.split(separator: "\n").first { $0.hasSuffix(" " + name) }?.split(separator: " ") ?? []
            guard row.count == 2, let want = row.first.map({ String($0) }) else { throw Trouble(errorDescription: "The download changed. iMutter needs an update for this.") }
            let (zip, _) = try await URLSession.shared.download(from: URL(string: base + name)!, delegate: Watch { f in Task { @MainActor in progress(f) } })
            defer { try? FileManager.default.removeItem(at: zip) }
            guard try await Task.detached(operation: { SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined() }).value == want else { throw Trouble(errorDescription: "The download was damaged. Try again.") }
            let new = Paths.root.appending(path: "yt-dlp-new")
            try? FileManager.default.removeItem(at: new)
            let unzip = Process()
            unzip.executableURL = URL(filePath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, new.path]
            try unzip.run()
            await Task.detached { unzip.waitUntilExit() }.value
            guard unzip.terminationStatus == 0, FileManager.default.fileExists(atPath: new.appending(path: "yt-dlp_macos").path) else { try? FileManager.default.removeItem(at: new); throw Trouble(errorDescription: "The download couldn’t be opened. Try again.") }
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: new.appending(path: "yt-dlp_macos").path)
            try version.write(to: new.appending(path: "version.txt"), atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(at: Self.folder)
            try FileManager.default.moveItem(at: new, to: Self.folder)
            ownsHelper = true
            return true
        } catch let e as URLError { if e.code == .cancelled { throw CancellationError() }; throw Trouble(errorDescription: "Couldn’t reach GitHub. Check your internet.") }
    }

    func removeHelper() { try? FileManager.default.removeItem(at: Self.folder); ownsHelper = false }
}

/// yt-dlp needs something that runs JavaScript for YouTube links. Every Mac has one, so yt-dlp starts iMutter, and iMutter passes the script on to it, the way QuickJS would take it.
enum JavaScript {
    /// Set for yt-dlp, and for whatever it starts.
    static let sign = "IMUTTER_JAVASCRIPT"

    /// Has to be the first thing iMutter does. Never comes back if this is for yt-dlp.
    static func runIfAsked() {
        guard getenv(sign) != nil else { return }
        let said = CommandLine.arguments
        guard said.count == 3, said[1] == "--script" else { print("QuickJS-ng version 1.0.0"); exit(1) }
        let engine = "/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc"
        var words = [engine, "-e", "globalThis.console={log:(...a)=>print(...a)}", said[2]].map { strdup($0) } + [nil]
        execv(engine, &words)
        exit(1)
    }
}
