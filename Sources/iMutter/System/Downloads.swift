import CryptoKit
import Foundation
import Observation

/// Gets the models the first time. They come straight from Hugging Face and are checked before use.
@MainActor @Observable
final class Downloads {
    static let shared = Downloads()
    enum Status: Equatable { case missing, downloading(Double), checking, ready, failed(String) }
    private(set) var speech: Status = SpeechEngine.isDownloaded ? .ready : .missing
    private(set) var language: Status = LanguageModel.isDownloaded ? .ready : .missing
    private(set) var voice: Status = Voice.hasModel ? .ready : .missing
    var isReady: Bool { speech == .ready && language == .ready }

    private static let gemma = URL(string: "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/main/gemma-4-E4B_q4_0-it.gguf")!
    private static let gemmaHash = "676c35070db6dbe52f93e9c864ee0fba4eddea94b9c875d9cb10daff453fbaee"
    private static let voiceBase = "https://huggingface.co/FluidInference/speaker-diarization-coreml/resolve/main/"

    func getAll() { getSpeech(); getLanguage() }

    func getSpeech() {
        guard speech != .ready, !isBusy(speech) else { return }
        speech = .downloading(0)
        Task {
            do {
                try await SpeechEngine.download { f in Task { @MainActor in if case .downloading = self.speech { self.speech = .downloading(f) } } }
                speech = SpeechEngine.isDownloaded ? .ready : .failed("The download was incomplete. Try again.")
                try await SpeechEngine.shared.load()
            } catch { speech = .failed(error.localizedDescription) }
        }
    }

    func getLanguage() {
        guard language != .ready, !isBusy(language) else { return }
        language = .downloading(0)
        Task {
            do {
                let file = try await Fetch().get(Self.gemma) { f in Task { @MainActor in if case .downloading = self.language { self.language = .downloading(f) } } }
                language = .checking
                guard try await Self.hash(file) == Self.gemmaHash else { try? FileManager.default.removeItem(at: file); language = .failed("The download was damaged. Try again."); return }
                try FileManager.default.moveItem(at: file, to: Paths.gemma)
                language = .ready
            } catch { language = .failed(error.localizedDescription) }
        }
    }

    /// The small model that recognizes a voice. Only needed for "Only my voice".
    func getVoice() async -> Bool {
        if Voice.hasModel { return true }
        voice = .downloading(0)
        do {
            struct Entry: Decodable { let type: String, path: String }
            let list = URL(string: "https://huggingface.co/api/models/FluidInference/speaker-diarization-coreml/tree/main/\(Voice.modelName)?recursive=true")!
            let files = try JSONDecoder().decode([Entry].self, from: await URLSession.shared.data(from: list).0).filter { $0.type == "file" && !$0.path.contains("..") }
            let temporary = Paths.voice.appending(path: "download")
            try? FileManager.default.removeItem(at: temporary)
            for (i, file) in files.enumerated() {
                let to = temporary.appending(path: file.path)
                try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                let (got, _) = try await URLSession.shared.download(from: URL(string: Self.voiceBase + file.path)!)
                try FileManager.default.moveItem(at: got, to: to)
                voice = .downloading(Double(i + 1) / Double(files.count))
            }
            try FileManager.default.moveItem(at: temporary.appending(path: Voice.modelName), to: Paths.voice.appending(path: Voice.modelName))
            try? FileManager.default.removeItem(at: temporary)
            voice = .ready
            return true
        } catch { voice = .failed(error.localizedDescription); return false }
    }

    private func isBusy(_ s: Status) -> Bool { if case .downloading = s { true } else { s == .checking } }

    nonisolated private static func hash(_ file: URL) async throws -> String {
        try await Task.detached {
            let handle = try FileHandle(forReadingFrom: file)
            var sum = SHA256()
            while let part = try handle.read(upToCount: 8 << 20), !part.isEmpty { sum.update(data: part) }
            return sum.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
    }
}

/// One big download with progress.
private final class Fetch: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var done: CheckedContinuation<URL, Error>?
    private var progress: (@Sendable (Double) -> Void)?

    func get(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        self.progress = progress
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { done = $0; session.downloadTask(with: url).resume() }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress?(Double(totalBytesWritten) / Double(max(totalBytesExpectedToWrite, 1)))
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let kept = Paths.language.appending(path: "download.part")
        try? FileManager.default.removeItem(at: kept)
        do { try FileManager.default.moveItem(at: location, to: kept); done?.resume(returning: kept) } catch { done?.resume(throwing: error) }
        done = nil
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { if let error { done?.resume(throwing: error); done = nil } }
}

/// Looks on GitHub for a newer version, only when asked.
@MainActor @Observable
final class Updates {
    static let shared = Updates()
    static let page = URL(string: "https://github.com/jonahfeinberg/iMutter/releases")!
    private(set) var message = ""
    private(set) var found: URL?
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1" }

    func check() {
        message = "Checking…"
        found = nil
        Task {
            struct Release: Decodable { let tag_name: String, html_url: URL }
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/jonahfeinberg/iMutter/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request) else { message = "Couldn’t reach GitHub. Check your internet."; return }
            guard (response as? HTTPURLResponse)?.statusCode == 200, let release = try? JSONDecoder().decode(Release.self, from: data) else { message = "No updates have been published yet."; return }
            let new = release.tag_name.trimmingCharacters(in: .init(charactersIn: "v"))
            if new.compare(Self.version, options: .numeric) == .orderedDescending, release.html_url.host() == "github.com" { found = release.html_url; message = "Version \(new) is ready." } else { message = "You have the newest version." }
        }
    }
}
