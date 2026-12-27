import AVFoundation

/// Short sounds made in code: struck glass, water drops, felt mallets and a soft tap, each with a little room around it.
@MainActor
enum Chime {
    enum Kind: CaseIterable { case start, stop, error }
    private static var players: [String: AVAudioPlayer] = [:]
    private static let rate = 44100.0

    static func play(_ kind: Kind) { play(kind, as: Settings.shared.choices.sounds) }

    static func play(_ kind: Kind, as style: Choices.Sounds) {
        guard style != .off else { return }
        let key = "\(style)\(kind)"
        if players[key] == nil { players[key] = try? AVAudioPlayer(data: file(sound(kind, style))) }
        players[key]?.volume = Float(0.92 * pow(Settings.shared.choices.volume(style), 1.7))
        players[key]?.currentTime = 0
        players[key]?.play()
    }

    /// Start, a breath, then stop: what a dictation sounds like.
    static func preview(_ style: Choices.Sounds) {
        play(.start, as: style)
        Task { try? await Task.sleep(for: .milliseconds(750)); play(.stop, as: style) }
    }

    /// One struck note: partials given as (pitch ratio, loudness, seconds to fade).
    private struct Note { var at: Double, pitch: Double, partials: [(Double, Double, Double)], attack = 0.003, slide = 1.0, loud = 1.0 }

    static func sound(_ kind: Kind, _ style: Choices.Sounds) -> [(Float, Float)] {
        let e5 = 659.26, b5 = 987.77, a4 = 440.0, d5 = 587.33, c4 = 261.63
        let notes: [Note]
        switch style {
        case .glass:
            let glass = [(1.0, 1.0, 0.34), (2.0, 0.28, 0.2), (2.76, 0.2, 0.12), (5.4, 0.07, 0.05)]
            notes = switch kind {
            case .start: [Note(at: 0, pitch: e5, partials: glass, loud: 0.75), Note(at: 0.075, pitch: b5, partials: glass)]
            case .stop: [Note(at: 0, pitch: b5, partials: glass, loud: 0.7), Note(at: 0.075, pitch: e5, partials: glass)]
            case .error: [Note(at: 0, pitch: a4, partials: glass), Note(at: 0.11, pitch: a4 * 0.944, partials: glass)]
            }
        case .bubbly:
            // A drop's pitch rises as its air bubble shrinks.
            let drop = [(1.0, 1.0, 0.06), (2.0, 0.12, 0.03)]
            notes = switch kind {
            case .start: [Note(at: 0, pitch: 420, partials: drop, attack: 0.004, slide: 2.3, loud: 0.8), Note(at: 0.085, pitch: 640, partials: drop, attack: 0.004, slide: 2.5)]
            case .stop: [Note(at: 0, pitch: 640, partials: drop, attack: 0.004, slide: 2.0, loud: 0.8), Note(at: 0.085, pitch: 360, partials: drop, attack: 0.004, slide: 1.9)]
            case .error: [Note(at: 0, pitch: 300, partials: drop, attack: 0.004, slide: 0.6), Note(at: 0.12, pitch: 240, partials: drop, attack: 0.004, slide: 0.6)]
            }
        case .felt:
            let felt = [(1.0, 1.0, 0.24), (3.93, 0.16, 0.05), (9.2, 0.03, 0.02)]
            notes = switch kind {
            case .start: [Note(at: 0, pitch: a4, partials: felt, attack: 0.006, loud: 0.8), Note(at: 0.095, pitch: e5, partials: felt, attack: 0.006)]
            case .stop: [Note(at: 0, pitch: d5, partials: felt, attack: 0.006, loud: 0.8), Note(at: 0.095, pitch: a4, partials: felt, attack: 0.006)]
            case .error: [Note(at: 0, pitch: c4, partials: felt, attack: 0.006), Note(at: 0.12, pitch: c4 * 0.89, partials: felt, attack: 0.006)]
            }
        case .tap:
            let tap = [(1.0, 1.0, 0.022), (2.4, 0.5, 0.012), (6.1, 0.22, 0.005)]
            notes = switch kind {
            case .start: [Note(at: 0, pitch: 330, partials: tap, attack: 0.001)]
            case .stop: [Note(at: 0, pitch: 230, partials: tap, attack: 0.001)]
            case .error: [Note(at: 0, pitch: 200, partials: tap, attack: 0.001), Note(at: 0.09, pitch: 200, partials: tap, attack: 0.001)]
            }
        case .off: notes = []
        }
        let length = style == .tap ? 0.35 : style == .bubbly ? 0.6 : 1.3, count = Int(length * rate)
        var dry = [Double](repeating: 0, count: count)
        for note in notes {
            let first = Int(note.at * rate)
            for (ratio, loud, fade) in note.partials {
                var phase = 0.0
                for i in 0..<(count - first) {
                    let t = Double(i) / rate
                    let pitch = note.pitch * ratio * (note.slide == 1 ? 1 : pow(note.slide, min(t / 0.09, 1)))
                    phase += 2 * .pi * pitch / rate
                    dry[first + i] += sin(phase) * loud * note.loud * min(t / note.attack, 1) * exp(-t / fade)
                }
            }
        }
        // A few quiet echoes, different on each side, make it sit in a room instead of inside the ear.
        let room = style == .tap ? 0.1 : 0.22
        func side(_ taps: [Double]) -> [Double] {
            var out = dry, soft = 0.0
            for (n, delay) in taps.enumerated() {
                let shift = Int(delay * rate), level = room * pow(0.72, Double(n))
                soft = 0
                for i in shift..<count { soft += (dry[i - shift] - soft) * 0.25; out[i] += soft * level }
            }
            return out
        }
        let left = side([0.011, 0.023, 0.041, 0.067, 0.097]), right = side([0.013, 0.029, 0.047, 0.073, 0.109])
        let peak = max(left.map(abs).max() ?? 1, right.map(abs).max() ?? 1, 0.0001), end = Int(0.03 * rate)
        return (0..<count).map { i in
            let fade = min(Double(count - i) / Double(end), 1) * 0.6 / peak
            return (Float(left[i] * fade), Float(right[i] * fade))
        }
    }

    private static func file(_ sound: [(Float, Float)]) -> Data {
        func number<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        var data = Data("RIFF".utf8)
        let size = sound.count * 4
        data += number(UInt32(36 + size))
        data += Data("WAVEfmt ".utf8)
        data += number(UInt32(16)) + number(UInt16(1)) + number(UInt16(2))
        data += number(UInt32(rate)) + number(UInt32(rate) * 4)
        data += number(UInt16(4)) + number(UInt16(16))
        data += Data("data".utf8) + number(UInt32(size))
        for (l, r) in sound { data += number(Int16(l * 32000)) + number(Int16(r * 32000)) }
        return data
    }
}
