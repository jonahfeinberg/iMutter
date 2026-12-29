import Accelerate
import FluidAudio
import Foundation

/// Turns 16 kHz mono audio into text on this Mac, one request at a time.
actor SpeechEngine {
    static let shared = SpeechEngine()
    static var isDownloaded: Bool { AsrModels.modelsExist(at: Paths.speech, version: .v2) }
    private var manager: AsrManager?

    var isLoaded: Bool { manager != nil }

    /// Takes the model from another app that uses the same one. True if it's here now.
    static func adopt() -> Bool {
        if isDownloaded { return true }
        let files = FileManager.default, from = Paths.pretend("IMUTTER_ELSEWHERE").map { URL(filePath: $0).appending(path: "Library/Application Support/FluidAudio/Models/" + Paths.speech.lastPathComponent) } ?? AsrModels.defaultCacheDirectory(for: .v2)
        guard AsrModels.modelsExist(at: from, version: .v2) else { return false }
        let copy = Paths.speech.deletingLastPathComponent().appending(path: "found-" + Paths.speech.lastPathComponent)
        try? files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: copy)
        do {
            try files.copyItem(at: from.resolvingSymlinksInPath(), to: copy)
            // What's left of a download that never finished.
            if files.fileExists(atPath: Paths.speech.path) { try files.removeItem(at: Paths.speech) }
            try files.moveItem(at: copy, to: Paths.speech)
        } catch { try? files.removeItem(at: copy) }
        return isDownloaded
    }

    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await AsrModels.download(to: Paths.speech, version: .v2) { progress($0.fractionCompleted) }
    }

    /// Lets go of the model, so its files can be removed.
    func unload() { manager = nil }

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
        let levels = stride(from: 0, to: samples.count - 319, by: 320).map { i in samples[i..<i + 320].reduce(Float(0)) { $0 + $1 * $1 }.squareRoot() }.filter { $0 > 0.0005 }.sorted()
        guard levels.count >= 5 else { return true }
        return levels[levels.count / 10] > levels[levels.count * 9 / 10] * 0.45
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await load()
        guard let manager else { return "" }
        // The model needs at least a second of audio.
        let padded = samples + [Float](repeating: 0, count: max(0, 16000 - samples.count))
        var state = try TdtDecoderState()
        let text = try await manager.transcribe(padded, decoderState: &state).text.trimmingCharacters(in: .whitespacesAndNewlines)
        if Phrase.matches(LiveListener.hums, text), Self.isSteady(samples) || Voicing.start(samples) == nil { return "" }
        guard text.isEmpty, samples.count < 48000, samples.contains(where: { abs($0) > 0.03 }) else { return text }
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
    private let sound: [Float]

    /// `early` is sound from before this started listening.
    init(boost: Bool = true, chime: [Float]? = nil, early: [Float] = [], keepsVoice: (@Sendable ([Float]) async -> Bool)? = nil) {
        self.boost = boost
        self.chime = chime
        sound = chime ?? []
        self.keepsVoice = keepsVoice
        (audio, all, original) = (early, early, chime == nil ? [] : early)
    }

    /// What it sounded like with the start sound still in it.
    private var original: [Float] = []
    /// The words so far. Little noises don't count.
    var text: String { Phrase.matches(Self.hums, heard.text) ? "" : heard.text }
    /// At least a quarter second was loud enough to be somebody talking.
    var hadVoice: Bool { keepsVoice == nil && !SpeechEngine.isSteady(all) && Self.levels(all).count { $0 > 0.02 } > 12 }

    func add(_ samples: [Float]) { audio += samples; all += samples; untouched? += samples }
    var seconds: Double { Double(all.count) / Double(Self.rate) }

    /// Takes the start sound out, with everything heard so far to go by.
    private func removeChime(isLast: Bool = false) {
        guard let chime else { return }
        audio = Echo.remove(chime, from: all)
        if isLast || all.count >= Echo.reach(chime) { (original, untouched) = (all, audio == all ? nil : all); all = audio; self.chime = nil }
    }

    /// The same sound with the start sound still in it. Only until it's clear which one to go by.
    private var untouched: [Float]?

    /// A soft first word under the start sound, like the "open" in "open Claude", can get taken out along with it. So this reads it both ways,
    /// and if there was a word in front, it stays. Needs a few words to tell, unless it's the last chance.
    private func keepFirstWord(isLast: Bool = false) async throws {
        guard let other = untouched, chime == nil else { return }
        let text = try await words(audio), count = Phrase.words(text).count
        guard isLast || count > 1 || seconds > 3 else { return }
        let fuller = try await SpeechEngine.shared.transcribe(prepared(other))
        // More sound can have come in while it was reading.
        if Self.hasFirstWord(fuller, text), let now = untouched { audio = now; all = now }
        untouched = nil
    }

    /// True if `fuller` is the same thing with something real in front, and not the hum the start sound turns into.
    static func hasFirstWord(_ fuller: String, _ text: String) -> Bool {
        let a = Phrase.words(fuller).map { Phrase.bare($0) }.filter { !$0.isEmpty }, b = Phrase.words(text).map { Phrase.bare($0) }.filter { !$0.isEmpty }
        // "Undo" that lost its start is "do".
        if a.count == b.count, let x = a.first, let y = b.first, x != y, x.hasSuffix(y), a.dropFirst() == b.dropFirst() { return true }
        guard a.count > b.count, !b.isEmpty, a.count - b.count <= 4, !Phrase.matches(hums, a[..<(a.count - b.count)].joined(separator: " ")) else { return false }
        // The rest can be heard a little differently.
        func bones(_ s: String) -> String { Rules.sound(s).filter { !"aeiou".contains($0) } }
        let alike = zip(a.suffix(b.count), b).count { $0 == $1 || Phrase.distance(Rules.sound($0), Rules.sound($1)) <= max(1, $1.count / 3) || (bones($0).count > 1 && bones($0) == bones($1)) }
        return alike * 2 >= b.count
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
            if chime == nil { audio = Array(audio.suffix(Self.rate / 2)); untouched = nil }
            heard.quiet = max(heard.quiet, quiet)
            return heard.text.isEmpty ? nil : heard
        }
        // Before anything settles, this has to be decided.
        try await keepFirstWord(isLast: quiet >= 0.8 && chime == nil)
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
        let text = try await words(reading)
        // A hum this early is most likely what's left of the start sound. If it was real, it shows a moment later.
        if chime != nil, Phrase.matches(Self.hums, text) { return nil }
        heard.current = text
        heard.quiet = quiet
        return heard
    }

    /// The last read after the keys are let go. Short dictations are read again as a whole, which punctuates better.
    func finish() async throws -> Heard {
        removeChime(isLast: true)
        let live = heard.text, had = Phrase.words(live).count
        try await keepFirstWord(isLast: true)
        if !audio.isEmpty, !heard.current.isEmpty || Self.levels(audio).contains(where: { $0 > 0.0025 }) {
            let hadPauses = !heard.settled.isEmpty
            if hadPauses, keepsVoice == nil, seconds < 14 {
                let whole = try await words(all)
                if Phrase.words(whole).count >= Phrase.words(heard.settled).count, Phrase.words(whole).count * 2 >= had { heard.settled = whole; heard.current = ""; return heard }
            }
            try await settle(upTo: audio.count)
        }
        heard.current = ""
        // Words that were already on screen don't just vanish. Read it all once more, and if that finds nothing, keep them.
        if heard.settled.isEmpty, keepsVoice == nil, !Phrase.matches(Self.hums, live) {
            let whole = try await words(all)
            heard.settled = whole.isEmpty ? live : whole
        }
        // Most of it can't go missing either.
        if keepsVoice == nil, had >= 4, Phrase.words(heard.settled).count * 2 < had { heard.settled = live }
        // Quick words right at the start can get taken out together with the start sound. Some of those sound like a word all by themselves.
        if heard.settled.isEmpty, live.isEmpty, keepsVoice == nil, !original.isEmpty, original.count < Self.rate * 5, !Echo.isAlone(sound, in: original) {
            let first = try await words(original)
            if !Phrase.matches(Self.hums, first) { heard.settled = first }
        }
        return heard
    }

    private func settle(upTo count: Int) async throws {
        let part = Array(audio.prefix(count)), isMine = await keepsVoice?(part) ?? true
        // Letting go of the keys can cancel this. The sound stays until its words are safe, or they'd be gone for good.
        let text = isMine ? try await words(part) : ""
        audio.removeFirst(min(count, audio.count))
        heard.current = ""
        if !text.isEmpty { heard.settled = [heard.settled, text].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    private func words(_ samples: [Float]) async throws -> String {
        let sound = prepared(samples), text = try await SpeechEngine.shared.transcribe(sound)
        return try await Self.withoutFakeStart(text, sound)
    }

    /// A breath, a key's click or the hiss of a room can turn into a "yeah" in front of the real words. If it's gone when reading from where the voice begins, nobody said it.
    static func withoutFakeStart(_ text: String, _ sound: [Float]) async throws -> String {
        let all = Phrase.words(text).map(String.init)
        guard all.count > 1, Phrase.matches(hums, all[0]), Phrase.bare(all[0]) != "oh", let start = Voicing.start(sound), start > 4800 else { return text }
        let rest = Array(all.drop { Phrase.matches(hums, $0) })
        guard !rest.isEmpty else { return text }
        let again = try await SpeechEngine.shared.transcribe(Array(sound[(start - 4000)...])), now = Phrase.words(again).map { Phrase.bare($0) }
        // The rest has to be the same, or reading from there cut something off.
        return now.prefix(3) == rest.map { Phrase.bare($0) }.prefix(3) && abs(now.count - rest.count) <= 1 ? again : text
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

/// Tells a voice from a noise. A voice repeats itself 70 to 400 times a second, and a breath, a click or a hissing room doesn't.
enum Voicing {
    private static let window = 480, hop = 320, short = 40, long = 230

    /// Where somebody's voice begins, or nil if it's only noise.
    static func start(_ samples: [Float]) -> Int? {
        guard samples.count > window + long else { return nil }
        // Low rumble repeats itself a little too, so only the change from one moment to the next counts.
        var s = [Float](repeating: 0, count: samples.count)
        for i in 1..<samples.count { s[i] = samples[i] - 0.7 * samples[i - 1] }
        let spots = stride(from: 0, to: s.count - window - long, by: hop).map { $0 }
        let levels = s.withUnsafeBufferPointer { p in spots.map { vDSP.rootMeanSquare(UnsafeBufferPointer(rebasing: p[$0..<$0 + window])) } }
        let real = levels.filter { $0 > 1e-5 }.sorted(), floor = real.isEmpty ? 0 : real[real.count / 10]
        var run = 0
        return s.withUnsafeBufferPointer { p in
            for (n, at) in spots.enumerated() {
                var best: Float = 0
                if levels[n] > max(floor * 1.3, 1e-5) {
                    let a = UnsafeBufferPointer(rebasing: p[at..<at + window]), power = vDSP.sumOfSquares(a)
                    for lag in short...long {
                        let b = UnsafeBufferPointer(rebasing: p[at + lag..<at + lag + window]), both = (power * vDSP.sumOfSquares(b)).squareRoot()
                        if both > 0 { best = max(best, vDSP.dot(a, b) / both) }
                    }
                }
                run = best > 0.5 ? run + 1 : 0
                if run == 4 { return spots[n - 3] }
            }
            return nil
        }
    }
}
