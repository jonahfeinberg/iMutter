import AVFoundation

/// Short, quiet tones made in code.
@MainActor
enum Chime {
    enum Kind { case start, stop, error }
    private static var players: [String: AVAudioPlayer] = [:]

    static func play(_ kind: Kind) {
        let style = Settings.shared.choices.sounds
        guard style != .off else { return }
        let key = "\(style)\(kind)"
        if players[key] == nil { players[key] = try? AVAudioPlayer(data: wave(kind, bubbly: style == .bubbly)) }
        players[key]?.volume = 0.22
        players[key]?.currentTime = 0
        players[key]?.play()
    }

    private static func wave(_ kind: Kind, bubbly: Bool) -> Data {
        let (from, to): (Double, Double) = switch kind { case .start: bubbly ? (320, 820) : (520, 660); case .stop: bubbly ? (760, 360) : (660, 520); case .error: (300, 220) }
        let rate = 44100.0, length = kind == .error ? 0.22 : bubbly ? 0.1 : 0.13, count = Int(rate * length)
        var phase = 0.0, sound = Data()
        for i in 0..<count {
            let t = Double(i) / Double(count)
            phase += 2 * .pi * (from + (to - from) * (bubbly ? t * t : t)) / rate
            let v = sin(phase) * min(t * 20, 1) * pow(1 - t, 1.6)
            withUnsafeBytes(of: Int16(v * 26000).littleEndian) { sound.append(contentsOf: $0) }
        }
        func number<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        var file = Data("RIFF".utf8)
        file += number(UInt32(36 + sound.count))
        file += Data("WAVEfmt ".utf8)
        file += number(UInt32(16)) + number(UInt16(1)) + number(UInt16(1))
        file += number(UInt32(44100)) + number(UInt32(88200))
        file += number(UInt16(2)) + number(UInt16(16))
        file += Data("data".utf8) + number(UInt32(sound.count))
        return file + sound
    }
}
