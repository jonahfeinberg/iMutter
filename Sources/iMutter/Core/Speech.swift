import FluidAudio
import Foundation

/// Turns 16 kHz mono audio into text on this Mac, one request at a time.
actor SpeechEngine {
    static let shared = SpeechEngine()
    static var isDownloaded: Bool { AsrModels.modelsExist(at: Paths.speech, version: .v2) }
    private var manager: AsrManager?

    var isLoaded: Bool { manager != nil }

    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await AsrModels.download(to: Paths.speech, version: .v2) { progress($0.fractionCompleted) }
    }

    func load() async throws {
        guard manager == nil else { return }
        let made = AsrManager(models: try await AsrModels.load(from: Paths.speech, version: .v2))
        manager = made
        // The first run after loading is slow, so get it out of the way now.
        _ = try? await transcribe([Float](repeating: 0, count: 16000))
    }

    /// The text, and where its last finished sentence ends: how many letters in, and the seconds between which nothing is said.
    func sentences(_ samples: [Float]) async throws -> (text: String, whole: (text: String, from: Double, to: Double)?) {
        try await load()
        guard let manager else { return ("", nil) }
        var state = try TdtDecoderState()
        let result = try await manager.transcribe(samples, decoderState: &state), all = result.text.trimmingCharacters(in: .whitespacesAndNewlines), tokens = result.tokenTimings ?? []
        let ends: [Int] = tokens.indices.dropLast().filter { i in
            guard let last = tokens[i].token.last, ".?!".contains(last) else { return false }
            return tokens[i + 1].token.first.map { $0 == " " || $0 == "▁" } ?? false
        }
        guard let at = ends.last(where: { tokens[$0].endTime > 5 }) else { return (all, nil) }
        let text = tokens[...at].map(\.token).joined().replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespaces)
        guard all.hasPrefix(text) else { return (all, nil) }
        // The dot can be put anywhere in the pause, so it's from the last word to the next one.
        let word = at > 0 ? tokens[at - 1].endTime : tokens[at].startTime
        return (all, (text, min(word, tokens[at + 1].startTime), tokens[at + 1].startTime))
    }

    /// A fan, a hum or hiss: just as loud the whole time, which talking never is. The model likes to hear "yeah" in those.
    static func isSteady(_ samples: [Float]) -> Bool {
        guard samples.count >= 3200, samples.count < 48000 else { return false }
        let levels = stride(from: 0, to: samples.count - 319, by: 320).map { i in samples[i..<i + 320].reduce(Float(0)) { $0 + $1 * $1 }.squareRoot() }.sorted()
        return levels[levels.count / 10] > levels[levels.count * 9 / 10] * 0.45
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await load()
        guard let manager else { return "" }
        // The model needs at least a second of audio.
        let padded = samples + [Float](repeating: 0, count: max(0, 16000 - samples.count))
        var state = try TdtDecoderState()
        let text = try await manager.transcribe(padded, decoderState: &state).text.trimmingCharacters(in: .whitespacesAndNewlines)
        if Phrase.matches(LiveListener.hums, text), Self.isSteady(samples) { return "" }
        guard text.isEmpty, samples.count < 24000, samples.contains(where: { abs($0) > 0.03 }) else { return text }
        // One quick word can get missed. With some quiet around it, it's usually heard.
        let quiet = [Float](repeating: 0, count: 16000)
        var again = try TdtDecoderState()
        return try await manager.transcribe(quiet + samples + quiet, decoderState: &again).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What the listener believes was said so far.
struct Heard: Equatable, Sendable {
    /// Finished stretches of speech. These don't change any more.
    var settled = ""
    /// The stretch being spoken now. This can still change.
    var current = ""
    /// Seconds of quiet at the end.
    var quiet = 0.0
    var text: String { [settled, current].filter { !$0.isEmpty }.joined(separator: " ") }
}

/// Listens to growing audio and keeps re-reading the current stretch, so words show up while they are being said.
///
/// The accurate speech model is fast enough to re-read several seconds of audio a few times a second. That gives
/// better words and punctuation than a small live model would.
actor LiveListener {
    private var audio: [Float] = []
    private var all: [Float] = []
    private var heard = Heard()
    private var loudest: Float = 0.004
    private let keepsVoice: (@Sendable ([Float]) async -> Bool)?
    private let boost: Bool

    static let rate = 16000
    /// Nothing but little noises.
    static let hums = #"^\W*((mm+|m+-?h*m+|hm+|uh+|um+|yeah|oh)\W*)*$"#
    private static let frame = 320  // 20 ms

    /// The start sound, while it can still be in what the microphone hears.
    private var chime: [Float]?

    init(boost: Bool = true, chime: [Float]? = nil, keepsVoice: (@Sendable ([Float]) async -> Bool)? = nil) {
        self.boost = boost
        self.chime = chime
        self.keepsVoice = keepsVoice
    }

    func add(_ samples: [Float]) { audio += samples; all += samples }
    var seconds: Double { Double(all.count) / Double(Self.rate) }

    /// Takes the start sound out, with everything heard so far to go by.
    private func removeChime(isLast: Bool = false) {
        guard let chime else { return }
        audio = Echo.remove(chime, from: all)
        if isLast || all.count >= Echo.reach(chime) { all = audio; self.chime = nil }
    }

    /// Reads what's new. Nil when there is nothing worth reading.
    func read() async throws -> Heard? {
        removeChime()
        let levels = Self.levels(audio)
        guard let top = levels.max(), top > 0.0015 else { return nil }
        loudest = max(loudest * 0.98, top)
        let bar = max(0.0012, min(loudest * 0.12, 0.02))
        let quietFrames = levels.reversed().prefix { $0 < bar }.count
        let quiet = Double(quietFrames) * 0.02
        let hasSpeech = levels.contains { $0 >= bar }
        guard hasSpeech else {
            // Only room noise. Keep a little lead-in and wait.
            if chime == nil { audio = Array(audio.suffix(Self.rate / 2)) }
            heard.quiet = max(heard.quiet, quiet)
            return heard.text.isEmpty ? nil : heard
        }
        let length = Double(audio.count) / Double(Self.rate)
        if quiet >= 0.8, length > 1, chime == nil {
            try await settle(upTo: audio.count)
            heard.quiet = quiet
            return heard
        }
        if length > 13 {
            // Cut at the quietest moment in the recent past, so no word is split.
            let from = levels.count / 2, to = levels.count - 40
            let cut = (from..<to).min { a, b in Self.around(levels, a) < Self.around(levels, b) } ?? from
            try await settle(upTo: cut * Self.frame)
        }
        let reading = audio
        let text = try await SpeechEngine.shared.transcribe(prepared(reading))
        // A hum this early is most likely what's left of the start sound. If it was real, it shows a moment later.
        if chime != nil, Phrase.matches(Self.hums, text) { return nil }
        heard.current = text
        heard.quiet = quiet
        return heard
    }

    /// The last read after the keys are let go. Short dictations are read again as a whole, which punctuates better.
    func finish() async throws -> Heard {
        removeChime(isLast: true)
        let live = heard.text
        if !audio.isEmpty, !heard.current.isEmpty || Self.levels(audio).contains(where: { $0 > 0.0025 }) {
            let hadPauses = !heard.settled.isEmpty
            if hadPauses, keepsVoice == nil, seconds < 14 {
                let whole = try await SpeechEngine.shared.transcribe(prepared(all))
                if Phrase.words(whole).count >= Phrase.words(heard.settled).count { heard.settled = whole; heard.current = ""; return heard }
            }
            try await settle(upTo: audio.count)
        }
        heard.current = ""
        // Words that were already on screen don't just vanish. Read it all once more, and if that finds nothing, keep them.
        if heard.settled.isEmpty, keepsVoice == nil, !Phrase.matches(Self.hums, live) {
            let whole = try await SpeechEngine.shared.transcribe(prepared(all))
            heard.settled = whole.isEmpty ? live : whole
        }
        return heard
    }

    private func settle(upTo count: Int) async throws {
        let part = Array(audio.prefix(count)), isMine = await keepsVoice?(part) ?? true
        // Letting go of the keys can cancel this. The sound stays until its words are safe, or they'd be gone for good.
        let text = isMine ? try await SpeechEngine.shared.transcribe(prepared(part)) : ""
        audio.removeFirst(min(count, audio.count))
        heard.current = ""
        if !text.isEmpty { heard.settled = [heard.settled, text].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// Lifts quiet speech, such as whispering, to a normal level.
    private func prepared(_ samples: [Float]) -> [Float] {
        guard boost, let peak = samples.map(abs).max(), peak > 0.002, peak < 0.25 else { return samples }
        let gain = min(0.5 / peak, 30)
        return samples.map { $0 * gain }
    }

    private static func levels(_ samples: [Float]) -> [Float] {
        stride(from: 0, to: samples.count - frame + 1, by: frame).map { start in
            var sum: Float = 0
            for i in start..<start + frame { sum += samples[i] * samples[i] }
            return (sum / Float(frame)).squareRoot()
        }
    }

    private static func around(_ levels: [Float], _ i: Int) -> Float { levels[max(0, i - 3)...min(levels.count - 1, i + 3)].reduce(0, +) }
}
