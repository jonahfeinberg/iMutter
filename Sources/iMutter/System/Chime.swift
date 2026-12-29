import AVFoundation

/// The start, stop and error sounds. They're made by sounds/make-sounds.swift when the app is built.
@MainActor
enum Chime {
    enum Kind: String { case start, stop, error }
    private static var players: [String: AVAudioPlayer] = [:]
    private static var next: Task<Void, Never>?

    static func play(_ kind: Kind) { play(kind, as: Settings.shared.choices.sounds) }

    static func play(_ kind: Kind, as sound: Choices.Sounds) {
        guard sound != .off, let player = player(kind, sound) else { return }
        player.volume = Float(pow(Settings.shared.choices.volume(sound), 1.7))
        player.currentTime = 0
        player.play()
    }

    /// How long a sound lasts, in seconds. Zero when it won't be heard.
    static func length(_ kind: Kind) -> Double { let c = Settings.shared.choices; return c.sounds == .off || c.volume(c.sounds) == 0 ? 0 : player(kind, c.sounds)?.duration ?? 0 }

    /// For a timer that's done. It's heard even when the other sounds are off.
    static func ring() {
        Hush.end()
        let sound = Settings.shared.choices.sounds == .off ? Choices.Sounds.marble : Settings.shared.choices.sounds
        for (i, kind) in [Kind.start, .stop].enumerated() {
            guard let player = player(kind, sound) else { continue }
            player.volume = 0.8
            player.currentTime = 0
            if i == 0 { player.play() } else { player.play(atTime: player.deviceCurrentTime + 0.45) }
        }
    }

    /// Start, a breath, then stop: what a dictation sounds like.
    static func preview(_ sound: Choices.Sounds) {
        next?.cancel()
        players.values.forEach { $0.stop() }
        play(.start, as: sound)
        next = Task { try? await Task.sleep(for: .milliseconds(800)); if !Task.isCancelled { play(.stop, as: sound) } }
    }

    /// The start sound as the microphone could hear it from the speakers, or nil when there is none.
    static func leak() -> [Float]? {
        let c = Settings.shared.choices
        guard c.sounds != .off, c.volume(c.sounds) > 0 else { return nil }
        if leaks[c.sounds] == nil, let url = url(.start, c.sounds) { leaks[c.sounds] = try? Checks.samples(url.path(percentEncoded: false)) }
        return leaks[c.sounds]
    }
    private static var leaks: [Choices.Sounds: [Float]] = [:]

    static func url(_ kind: Kind, _ sound: Choices.Sounds) -> URL? { Bundle.main.url(forResource: "\(sound)-\(kind)", withExtension: "wav", subdirectory: "sounds") }

    private static func player(_ kind: Kind, _ sound: Choices.Sounds) -> AVAudioPlayer? {
        let key = "\(sound)\(kind)"
        if players[key] == nil, let url = url(kind, sound) { players[key] = try? AVAudioPlayer(contentsOf: url); players[key]?.prepareToPlay() }
        return players[key]
    }

    private static var shapes: [Choices.Sounds: [Double]] = [:]
    /// How loud the start sound is over its first 0.45 seconds, for drawing.
    static func shape(_ sound: Choices.Sounds, bars: Int = 30) -> [Double] {
        if let done = shapes[sound] { return done }
        var out = [Double](repeating: 0, count: bars)
        if let url = url(.start, sound), let file = try? AVAudioFile(forReading: url), let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)), (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData?[0] {
            let step = Int(0.45 * file.fileFormat.sampleRate) / bars, end = Int(buffer.frameLength)
            for i in 0..<bars where i * step < end { for j in (i * step)..<min((i + 1) * step, end) { out[i] = max(out[i], Double(abs(data[j]))) } }
            let top = max(out.max() ?? 1, 0.001)
            out = out.map { $0 / top }
        }
        shapes[sound] = out
        return out
    }
}
