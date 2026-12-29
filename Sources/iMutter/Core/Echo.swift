import Accelerate
import Foundation

/// Takes iMutter's own start sound back out of a recording. The microphone hears it from the speakers,
/// and the speech model writes that little hum down as "mm-hmm".
///
/// The sound is known exactly, so this works out how the room changed it, subtracts that, and silences
/// whatever is left until the person really starts to talk.
enum Echo {
    private static let rate = 16000, frame = 320, taps = 800
    /// How far apart the sound and the recording can start.
    private static let early = 6400, late = 6400
    /// Room sound keeps going a little after the sound ends.
    private static let tail = 4800

    /// How much of a recording can still have the sound in it.
    static func reach(_ sound: [Float]) -> Int { sound.count + late + tail }

    /// `heard` starts at the start of the recording.
    static func remove(_ sound: [Float], from heard: [Float]) -> [Float] {
        let count = min(heard.count, reach(sound))
        guard count > frame * 4, sound.count > taps, let (at, match) = place(sound, in: Array(heard[..<count])), match > 0.3 else { return heard }
        // The sound as it would have been recorded: moved into place, with whatever played before the microphone was on cut off.
        let from = at - taps / 4
        var clean = [Float](repeating: 0, count: count)
        for i in 0..<sound.count where i + from >= 0 && i + from < count { clean[i + from] = sound[i] }
        let echo = shaped(clean, like: Array(heard[..<count]))
        var left = heard
        for i in 0..<count { left[i] -= echo[i] }
        // Talking starts where clearly more is left over than a trace of the sound.
        let a = levels(echo), b = levels(Array(left[..<count]))
        var trace: Float = 0, run = 0, start: Int?
        for i in b.indices {
            trace = max(a[i], trace * 0.93)
            run = b[i] > max(trace * 0.8, 0.0015) ? run + 1 : 0
            if run == 4 { start = i - 3; break }
        }
        let quiet = start.map { max(0, $0 - 5) * frame } ?? count
        for i in 0..<quiet { left[i] = 0 }
        return left
    }

    /// True if there's nothing in a recording but the sound.
    static func isAlone(_ sound: [Float], in heard: [Float]) -> Bool {
        let count = min(heard.count, reach(sound)), part = Array(heard[..<count])
        guard count > frame * 4, sound.count > taps, let (at, match) = place(sound, in: part), match > 0.3 else { return false }
        let from = at - taps / 4
        var clean = [Float](repeating: 0, count: count)
        for i in 0..<sound.count where i + from >= 0 && i + from < count { clean[i + from] = sound[i] }
        let echo = shaped(clean, like: part), left = zip(heard, echo + [Float](repeating: 0, count: heard.count - count)).map { $0 - $1 }
        // The very start still has echoes from before the microphone was on.
        return (levels(left).dropFirst(3).max() ?? 0) < max(0.004, (levels(part).max() ?? 0) * 0.15)
    }

    /// Where the sound begins in the recording (before zero if it began first), and how alike they are there.
    private static func place(_ sound: [Float], in heard: [Float]) -> (Int, Float)? {
        var best: (Int, Float)?
        func look(_ at: Int) {
            let skip = max(0, -at), begin = max(0, at), n = min(sound.count - skip, heard.count - begin)
            guard n > frame * 4 else { return }
            sound.withUnsafeBufferPointer { s in heard.withUnsafeBufferPointer { h in
                let x = UnsafeBufferPointer(rebasing: s[skip..<skip + n]), y = UnsafeBufferPointer(rebasing: h[begin..<begin + n])
                let power = (vDSP.sumOfSquares(x) * vDSP.sumOfSquares(y)).squareRoot()
                guard power > 0 else { return }
                // Loud parts of the sound say more than its fading end.
                let alike = abs(vDSP.dot(x, y)) / power
                if alike > best?.1 ?? 0 { best = (at, alike) }
            } }
        }
        for at in stride(from: -early, through: late, by: 4) { look(at) }
        if let rough = best?.0 { for at in rough - 4...rough + 4 { look(at) } }
        return best
    }

    /// The filter that makes `x` most like `y`, applied to `x`. It stands for the speakers, the room and the microphone.
    private static func shaped(_ x: [Float], like y: [Float]) -> [Float] {
        let n = x.count, padded = x + [Float](repeating: 0, count: taps), target = y + [Float](repeating: 0, count: taps)
        var auto = [Double](repeating: 0, count: taps), cross = auto
        x.withUnsafeBufferPointer { a in padded.withUnsafeBufferPointer { p in target.withUnsafeBufferPointer { t in
            for k in 0..<taps {
                auto[k] = Double(vDSP.dot(a, UnsafeBufferPointer(rebasing: p[k..<k + n])))
                cross[k] = Double(vDSP.dot(a, UnsafeBufferPointer(rebasing: t[k..<k + n])))
            }
        } } }
        guard auto[0] > 0 else { return [Float](repeating: 0, count: n) }
        auto[0] *= 1.001
        let filter = solve(auto, cross).map(Float.init)
        // Convolve: each tap adds a later, quieter copy.
        var out = [Float](repeating: 0, count: n)
        for k in 0..<taps where k < n {
            var g = filter[k]
            out.withUnsafeMutableBufferPointer { o in x.withUnsafeBufferPointer { s in vDSP_vsma(s.baseAddress!, 1, &g, o.baseAddress! + k, 1, o.baseAddress! + k, 1, vDSP_Length(n - k)) } }
        }
        return out
    }

    /// Levinson's way of solving a symmetric Toeplitz system.
    private static func solve(_ r: [Double], _ y: [Double]) -> [Double] {
        var f = [1.0], x = [y[0] / r[0]], error = r[0]
        for n in 1..<r.count {
            var miss = 0.0, short = 0.0
            for i in 0..<n { miss += f[i] * r[n - i]; short += x[i] * r[n - i] }
            let k = -miss / error
            var next = f + [0]
            for i in 0...n { next[i] += k * (i == 0 ? 0 : f[n - i]) }
            f = next
            error *= 1 - k * k
            guard error > 0 else { return x + [Double](repeating: 0, count: r.count - x.count) }
            let g = (y[n] - short) / error
            x.append(0)
            for i in 0...n { x[i] += g * f[n - i] }
        }
        return x
    }

    private static func levels(_ s: [Float]) -> [Float] {
        stride(from: 0, to: s.count - frame + 1, by: frame).map { at in s.withUnsafeBufferPointer { vDSP.rootMeanSquare(UnsafeBufferPointer(rebasing: $0[at..<at + frame])) } }
    }
}
