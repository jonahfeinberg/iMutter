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

    private static let gemma = Paths.pretend("IMUTTER_GEMMA").flatMap(URL.init) ?? URL(string: "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/main/gemma-4-E4B_q4_0-it.gguf")!
    private static let gemmaHash = Paths.pretend("IMUTTER_GEMMA_HASH") ?? "676c35070db6dbe52f93e9c864ee0fba4eddea94b9c875d9cb10daff453fbaee"
    private static let gemmaSize = Paths.pretend("IMUTTER_GEMMA_SIZE").flatMap(Int.init) ?? 5_154_941_280
    private static let voiceBase = "https://huggingface.co/FluidInference/speaker-diarization-coreml/resolve/main/"

    @ObservationIgnored private var speechTask: Task<Void, Never>?
    @ObservationIgnored private var languageTask: Task<Void, Never>?
    /// Goes up with every start and cancel, so a download that was stopped can't change anything afterwards.
    @ObservationIgnored private var speechRound = 0
    @ObservationIgnored private var languageRound = 0
    /// Where a stopped download of the big model can carry on from.
    @ObservationIgnored private var rest: Data?

    var isDownloading: Bool { isBusy(speech) || isBusy(language) }
    /// Something is left that nobody has started.
    var canStart: Bool { [speech, language].contains { $0 != .ready && !isBusy($0) } }

    // MARK: Models that are already on this Mac

    /// Looks where other apps keep their models, so nobody downloads five gigabytes twice.
    func findModels() async {
        async let a: Void = findSpeech()
        async let b: Void = findLanguage()
        _ = await (a, b)
    }

    private func findSpeech() async {
        guard speech == .missing else { return }
        speechRound += 1
        let mine = speechRound
        speech = .checking
        let found = await Task.detached(priority: .utility) { SpeechEngine.adopt() }.value
        guard mine == speechRound else { return }
        speech = found || SpeechEngine.isDownloaded ? .ready : .missing
        if wantsSpeech { wantsSpeech = false; getSpeech() }
    }

    private func findLanguage() async {
        guard language == .missing else { return }
        languageRound += 1
        let mine = languageRound
        language = .checking
        let found = await Self.adoptGemma()
        guard mine == languageRound else { return }
        language = found || LanguageModel.isDownloaded ? .ready : .missing
        if wantsLanguage { wantsLanguage = false; getLanguage() }
    }
    /// Someone pressed download while it was still looking.
    @ObservationIgnored private var wantsSpeech = false
    @ObservationIgnored private var wantsLanguage = false

    /// Hugging Face, LM Studio, llama.cpp and Ollama. Only the exact same file counts. The copy takes no extra space, since the Mac shares what's the same.
    nonisolated private static func adoptGemma() async -> Bool {
        await Task.detached(priority: .utility) {
            let files = FileManager.default, home = Paths.pretend("IMUTTER_ELSEWHERE").map { URL(filePath: $0) } ?? files.homeDirectoryForCurrentUser
            func size(_ url: URL) -> Int { (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
            func inside(_ folder: String) -> [URL] { (try? files.contentsOfDirectory(at: home.appending(path: folder), includingPropertiesForKeys: nil)) ?? [] }
            // These two name files by what's in them.
            var all = [home.appending(path: ".ollama/models/blobs/sha256-" + gemmaHash)] + inside(".cache/huggingface/hub").map { $0.appending(path: "blobs/" + gemmaHash) }
            all += inside("Library/Caches/llama.cpp").filter { $0.pathExtension == "gguf" }
            for folder in [".lmstudio/models", ".cache/lm-studio/models"] {
                for maker in inside(folder) { for model in inside(folder + "/" + maker.lastPathComponent) { all += inside([folder, maker.lastPathComponent, model.lastPathComponent].joined(separator: "/")).filter { $0.pathExtension == "gguf" } } }
            }
            // A download that finished right before iMutter was closed.
            all.append(Paths.language.appending(path: "download.part"))
            for one in all where size(one) == gemmaSize {
                let copy = Paths.language.appending(path: "found.part")
                try? files.removeItem(at: copy)
                do {
                    try files.copyItem(at: one.resolvingSymlinksInPath(), to: copy)
                    guard try await hash(copy) == gemmaHash else { try? files.removeItem(at: copy); continue }
                    try files.moveItem(at: copy, to: Paths.gemma)
                    return true
                } catch { try? files.removeItem(at: copy) }
            }
            return false
        }.value
    }

    // MARK: Removing them. They can always be downloaded again

    func removeSpeech() async {
        if Dictation.shared.isActive { Dictation.shared.cancel(quietly: true) }
        Transcriber.shared.stop()
        cancelSpeech()
        speechRound += 1
        await speechTask?.value
        await SpeechEngine.shared.unload()
        try? FileManager.default.removeItem(at: Paths.speech)
        speech = SpeechEngine.isDownloaded ? .ready : .missing
    }

    func removeLanguage() async {
        if Dictation.shared.isActive { Dictation.shared.cancel(quietly: true) }
        cancelLanguage()
        languageRound += 1
        await languageTask?.value
        await LanguageModel.shared.unload()
        forgetRest()
        for file in [Paths.gemma, Paths.language.appending(path: "download.part"), Paths.language.appending(path: "found.part")] { try? FileManager.default.removeItem(at: file) }
        language = LanguageModel.isDownloaded ? .ready : .missing
    }

    func removeAll() async {
        await removeSpeech()
        await removeLanguage()
        await Voice.shared.unload()
        // The first versions had other speech models, and those can still be here.
        for folder in [Paths.speech.deletingLastPathComponent(), Paths.voice] { try? FileManager.default.removeItem(at: folder) }
        voice = Voice.hasModel ? .ready : .missing
    }

    // MARK: Getting them

    func getAll() { getSpeech(); getLanguage() }

    func getSpeech() {
        if speech == .checking { wantsSpeech = true }
        guard speech != .ready, !isBusy(speech) else { return }
        speech = .downloading(0)
        speechRound += 1
        let mine = speechRound, old = speechTask
        speechTask = Task {
            await old?.value  // One that was just canceled may still be putting its files away.
            guard mine == speechRound else { return }
            do {
                try await SpeechEngine.download { f in Task { @MainActor in if mine == self.speechRound, case .downloading = self.speech { self.speech = .downloading(f) } } }
                guard mine == speechRound else { return }
                speech = SpeechEngine.isDownloaded ? .ready : .failed("The download was incomplete. Try again.")
                try await SpeechEngine.shared.load()
            } catch { if mine == speechRound { speech = .failed(error.localizedDescription) } }
        }
    }

    /// Stops, and keeps what's there so far. Downloading again carries on from it.
    func cancelSpeech() {
        guard case .downloading = speech else { return }
        speechRound += 1
        speechTask?.cancel()
        speech = .missing
    }

    func getLanguage() {
        // Only while it's looking around. After a download it's already the real thing.
        if language == .checking { wantsLanguage = true }
        guard language != .ready, !isBusy(language) else { return }
        wantsLanguage = false
        language = .downloading(0)
        languageRound += 1
        let mine = languageRound, old = languageTask
        languageTask = Task {
            await old?.value
            guard mine == languageRound else { return }
            do {
                let from = rest
                rest = nil
                let file = try await Fetch().get(Self.gemma, from: from) { f in Task { @MainActor in if mine == self.languageRound, case .downloading = self.language { self.language = .downloading(f) } } }
                // Canceled just as it finished: it's all here, so keep it.
                languageRound = mine
                language = .checking
                guard try await Self.hash(file) == Self.gemmaHash else { try? FileManager.default.removeItem(at: file); language = .failed("The download was damaged. Try again."); return }
                try FileManager.default.moveItem(at: file, to: Paths.gemma)
                language = .ready
            } catch {
                rest = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                if mine == languageRound { language = .failed(error.localizedDescription) }
            }
        }
    }

    func cancelLanguage() {
        guard case .downloading = language else { return }
        languageRound += 1
        languageTask?.cancel()
        language = .missing
    }

    /// A stopped download can be gigabytes, and it can't carry on after iMutter quits, so it shouldn't stay on the disk.
    func forgetRest() {
        guard let rest, let info = try? PropertyListSerialization.propertyList(from: rest, format: nil) as? [String: Any] else { return }
        self.rest = nil
        let names = [info["NSURLSessionResumeInfoTempFileName"] as? String, ((info["$objects"] as? [Any]) ?? []).compactMap { $0 as? String }.first { $0.hasPrefix("CFNetworkDownload_") && $0.hasSuffix(".tmp") }]
        for name in names.compactMap({ $0 }) where !name.contains("/") { try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: name)) }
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
        } catch { voice = Task.isCancelled ? .missing : .failed(error.localizedDescription); return false }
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

    /// Can be canceled. The error then holds what it takes to carry on later, if the server allows that.
    func get(_ url: URL, from rest: Data?, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        self.progress = progress
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = rest.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done = $0; task.resume() }
        } onCancel: { task.cancel { _ in } }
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
