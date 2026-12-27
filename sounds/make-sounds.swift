// Makes every start and stop sound as a WAV file. Run: swiftc -O make-sounds.swift -o /tmp/ms && /tmp/ms <folder>
import Foundation

let rate = 48000.0
struct Random { var s: UInt64; mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s % 2_000_001) / 1_000_000 - 1 } }
typealias Sound = [Double]
func blank(_ seconds: Double) -> Sound { Sound(repeating: 0, count: Int(seconds * rate)) }
func ease(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }

/// Struck things: (ratio, loudness, fade seconds) for each partial.
func strike(_ out: inout Sound, at: Double, _ pitch: Double, _ partials: [(Double, Double, Double)], attack: Double = 0.002, loud: Double = 1, slide: Double = 1, slideTime: Double = 0.05) {
    let first = Int(at * rate)
    for (ratio, level, fade) in partials {
        var phase = 0.0
        for i in first..<out.count {
            let t = Double(i - first) / rate
            phase += 2 * .pi * pitch * ratio * pow(slide, ease(t / slideTime)) / rate
            out[i] += sin(phase) * level * loud * ease(t / attack) * exp(-t / fade)
        }
    }
}
/// Electric piano: one sine bending another.
func velvet(_ out: inout Sound, at: Double, _ pitch: Double, loud: Double = 1) {
    let first = Int(at * rate)
    for i in first..<out.count {
        let t = Double(i - first) / rate, w = 2 * .pi * pitch * t
        out[i] += (sin(w + 1.3 * exp(-t / 0.09) * sin(w)) + 0.16 * sin(w * 14) * exp(-t / 0.025)) * loud * ease(t / 0.004) * exp(-t / 0.26)
    }
}
/// A plucked string.
func pluck(_ out: inout Sound, at: Double, _ pitch: Double, loud: Double = 1, soft: Double = 0.5) {
    var r = Random(s: 77), n = Int(rate / pitch), line = (0..<n).map { _ in r.next() }
    for _ in 0..<5 { var last = line[n - 1]; for i in 0..<n { let v = (line[i] + last) / 2; last = line[i]; line[i] = v } }
    n = line.count
    var at2 = 0
    let first = Int(at * rate)
    for i in first..<out.count {
        let t = Double(i - first) / rate, v = line[at2], next = line[(at2 + 1) % n]
        line[at2] = (v * (1 - soft) + next * soft) * 0.9955
        at2 = (at2 + 1) % n
        out[i] += v * loud * 2.2 * ease(t / 0.002) * exp(-t / 0.3)
    }
}
/// Filtered air. `shape` gives loudness and `tone` the filter's center, both over 0...1.
func air(_ out: inout Sound, at: Double, length: Double, q: Double, loud: Double, shape: (Double) -> Double, tone: (Double) -> Double) {
    var r = Random(s: 4242), low = 0.0, band = 0.0
    let first = Int(at * rate), count = Int(length * rate)
    for i in 0..<count where first + i < out.count {
        let x = Double(i) / Double(count), f = 2 * sin(.pi * min(tone(x), 9000) / rate)
        low += f * band
        let high = r.next() - low - band / q
        band += f * high
        out[first + i] += band * loud * shape(x)
    }
}

let n: [String: Double] = ["C4": 261.63, "D4": 293.66, "E4": 329.63, "G4": 392, "A4": 440, "B4": 493.88, "C5": 523.25, "D5": 587.33, "E5": 659.26, "G5": 783.99, "A5": 880, "B5": 987.77, "C6": 1046.5, "E6": 1318.5]
/// A closed-mouth hum that slides between two notes.
func hum(_ out: inout Sound, _ from: Double, _ to: Double, length: Double, loud: Double = 1) {
    var phase = 0.0
    for i in 0..<min(out.count, Int(length * rate)) {
        let t = Double(i) / rate, x = t / length
        phase += 2 * .pi * (from + (to - from) * ease(x * 1.5)) * (1 + 0.004 * sin(2 * .pi * 5.5 * t)) / rate
        out[i] += (sin(phase) + 0.3 * sin(2 * phase) + 0.09 * sin(3 * phase) + 0.02 * sin(4 * phase)) * loud * ease(t / 0.05) * ease((1 - x) / 0.55)
    }
}
/// Quieter than the rest at the same volume setting.
let softOnes: Set<String> = ["hush", "pillow", "cloud", "murmur", "dew", "feather", "moon", "cotton"]
let drop = [(1.0, 1.0, 0.045), (2.0, 0.1, 0.02)]

/// (file name, length, room 0...1, how to make it; `up` is true for start)
let all: [(String, Double, Double, (inout Sound, Bool) -> Void)] = [
    ("murmur", 0.6, 0.2, { s, up in hum(&s, up ? 175 : 247, up ? 247 : 175, length: 0.3) }),
    ("pillow", 0.4, 0.12, { s, up in
        strike(&s, at: 0, up ? 185 : 215, [(1, 1, 0.06), (2, 0.22, 0.03)], attack: 0.014, slide: up ? 1.3 : 0.72, slideTime: 0.09)
    }),
    ("moon", 1.0, 0.4, { s, up in
        strike(&s, at: 0, up ? n["A4"]! : n["E4"]!, [(1, 1, 0.2), (2, 0.05, 0.1)], attack: 0.03)
    }),
    ("cloud", 1.1, 0.5, { s, up in
        for (i, p) in (up ? ["C4", "G4", "D5"] : ["D5", "G4", "C4"]).enumerated() { strike(&s, at: Double(i) * 0.05, n[p]!, [(1, 1, 0.2), (1.003, 0.6, 0.2)], attack: 0.075, loud: up ? [0.9, 0.7, 0.35][i] : [0.35, 0.7, 0.9][i]) }
    }),
    ("cotton", 0.7, 0.25, { s, up in
        let muted = [(1.0, 1.0, 0.09), (2.0, 0.14, 0.05)]
        strike(&s, at: 0, up ? n["E4"]! : n["B4"]!, muted, attack: 0.012, loud: 0.75)
        strike(&s, at: 0.095, up ? n["B4"]! : n["E4"]!, muted, attack: 0.012)
    }),
    ("dew", 0.5, 0.4, { s, up in
        strike(&s, at: 0, up ? 560 : 700, [(1, 1, 0.035)], attack: 0.009, slide: up ? 1.45 : 0.72, slideTime: 0.06)
    }),
    ("hush", 0.5, 0.2, { s, up in
        air(&s, at: 0, length: 0.26, q: 1.1, loud: 0.5, shape: { pow(sin(.pi * pow($0, up ? 1.5 : 0.65)), 2) }, tone: { up ? 380 + 800 * $0 : 1180 - 800 * $0 })
    }),
    ("feather", 0.4, 0.15, { s, up in
        for k in 0..<2 { air(&s, at: Double(k) * 0.085, length: 0.08, q: 0.9, loud: k == 0 ? 0.3 : 0.45, shape: { pow(sin(.pi * pow($0, 0.7)), 2) }, tone: { _ in (up ? k == 1 : k == 0) ? 1900 : 1250 }) }
    }),
    ("bubble", 0.5, 0.22, { s, up in
        strike(&s, at: 0, up ? 380 : 760, drop, attack: 0.005, slide: up ? 2.2 : 0.5, slideTime: 0.07)
        strike(&s, at: 0.035, up ? n["E6"]! : n["B5"]!, [(1, 0.16, 0.13), (2.76, 0.035, 0.05)], attack: 0.006)
    }),
    ("droplet", 0.6, 0.38, { s, up in
        strike(&s, at: 0, up ? 640 : 520, drop, attack: 0.003, slide: up ? 1.9 : 1.45, slideTime: 0.045)
        if up { strike(&s, at: 0.085, 980, drop, attack: 0.003, loud: 0.45, slide: 1.8, slideTime: 0.035) }
    }),
    ("pop", 0.25, 0.08, { s, up in
        strike(&s, at: 0, up ? 300 : 520, [(1, 1, 0.018), (2, 0.2, 0.008)], attack: 0.0015, slide: up ? 2.6 : 0.45, slideTime: 0.022)
        air(&s, at: 0, length: 0.012, q: 1.2, loud: 0.35, shape: { pow(1 - $0, 3) }, tone: { _ in 3200 })
    }),
    ("marble", 0.55, 0.26, { s, up in
        let glass = [(1.0, 1.0, 0.05), (2.71, 0.5, 0.03), (5.15, 0.2, 0.014)]
        strike(&s, at: 0, up ? 1500 : 1880, glass, attack: 0.0008, loud: 0.65)
        strike(&s, at: 0.07, up ? 1880 : 1420, glass, attack: 0.0008)
    }),
    ("felt", 1.0, 0.3, { s, up in
        let felt = [(1.0, 1.0, 0.24), (2.0, 0.24, 0.13), (3.01, 0.08, 0.07), (4.03, 0.03, 0.04)]
        strike(&s, at: 0, up ? n["G4"]! : n["D5"]!, felt, attack: 0.007, loud: 0.75)
        strike(&s, at: 0.09, up ? n["D5"]! : n["G4"]!, felt, attack: 0.007)
        air(&s, at: 0, length: 0.03, q: 0.9, loud: 0.05, shape: { pow(1 - $0, 2) }, tone: { _ in 700 })
    }),
    ("kalimba", 0.9, 0.28, { s, up in
        let tine = [(1.0, 1.0, 0.2), (2.0, 0.1, 0.1), (6.27, 0.2, 0.028)]
        strike(&s, at: 0, up ? n["C5"]! : n["G5"]!, tine, attack: 0.0015, loud: 0.8)
        strike(&s, at: 0.08, up ? n["G5"]! : n["C5"]!, tine, attack: 0.0015)
    }),
    ("breath", 0.6, 0.3, { s, up in
        air(&s, at: 0, length: 0.32, q: 2.4, loud: 0.5, shape: { up ? pow($0, 1.4) * ease((1 - $0) / 0.22) : ease($0 / 0.12) * pow(1 - $0, 1.6) }, tone: { up ? 700 + 2300 * $0 : 2700 - 2000 * $0 })
        strike(&s, at: up ? 0.2 : 0, up ? n["E5"]! : n["A4"]!, [(1, 0.3, 0.12), (2, 0.05, 0.06)], attack: 0.03)
    }),
    ("halo", 1.1, 0.45, { s, up in
        let warm = [(1.0, 1.0, 0.22), (2.0, 0.12, 0.12), (1.004, 0.6, 0.22)]
        for (i, p) in (up ? ["C5", "G5", "E6"] : ["E5", "C5", "G4"]).enumerated() { strike(&s, at: Double(i) * 0.045, n[p]!, warm, attack: 0.045, loud: [0.8, 0.7, 0.42][i]) }
    }),
    ("wood", 0.35, 0.14, { s, up in
        let wood = [(1.0, 1.0, 0.028), (2.57, 0.4, 0.014), (4.9, 0.12, 0.006)]
        strike(&s, at: 0, up ? 520 : 690, wood, attack: 0.001, loud: 0.7)
        strike(&s, at: 0.075, up ? 690 : 460, wood, attack: 0.001)
    }),
    ("velvet", 1.0, 0.28, { s, up in
        velvet(&s, at: 0, up ? n["A4"]! : n["E5"]!, loud: 0.8)
        velvet(&s, at: 0.085, up ? n["E5"]! : n["A4"]!)
    }),
    ("latch", 0.22, 0.07, { s, up in
        let click = [(1.0, 1.0, 0.007), (2.3, 0.6, 0.004)]
        strike(&s, at: 0, up ? 1900 : 1300, click, attack: 0.0004, loud: 0.45)
        strike(&s, at: 0.03, up ? 230 : 170, [(1, 1, 0.02), (3.1, 0.3, 0.008)], attack: 0.0008)
        air(&s, at: 0.03, length: 0.01, q: 1, loud: 0.3, shape: { pow(1 - $0, 3) }, tone: { _ in up ? 2600 : 1700 })
    }),
    ("harp", 1.0, 0.32, { s, up in
        for (i, p) in (up ? ["C5", "E5", "B5"] : ["B5", "G5", "C5"]).enumerated() { pluck(&s, at: Double(i) * 0.055, n[p]!, loud: [0.7, 0.75, 0.95][i]) }
    }),
]

/// A small, soft room: many quiet echoes that get darker as they fade.
func room(_ dry: Sound, _ amount: Double, seed: UInt64) -> Sound {
    var r = Random(s: seed), out = dry, taps: [(Int, Double)] = []
    for i in 0..<240 { let t = 0.006 + 0.32 * pow(Double(i) / 240, 1.25) + abs(r.next()) * 0.002; taps.append((Int(t * rate), r.next() * exp(-t / 0.085))) }
    let level = amount / (taps.reduce(0) { $0 + $1.1 * $1.1 }).squareRoot()
    var soft = 0.0
    let dark = dry.map { x -> Double in soft += (x - soft) * 0.32; return soft }
    for (shift, g) in taps where shift < dry.count { for i in shift..<dry.count { out[i] += dark[i - shift] * g * level } }
    return out
}

func save(_ l: Sound, _ r: Sound, _ url: URL) throws {
    func b<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    let size = UInt32(l.count * 4)
    var d = Data("RIFF".utf8); d += b(36 + size); d += Data("WAVEfmt ".utf8)
    d += b(UInt32(16)); d += b(UInt16(1)); d += b(UInt16(2)); d += b(UInt32(rate)); d += b(UInt32(rate) * 4); d += b(UInt16(4)); d += b(UInt16(16))
    d += Data("data".utf8); d += b(size)
    for i in l.indices { d += b(Int16(max(-1, min(1, l[i])) * 32000)); d += b(Int16(max(-1, min(1, r[i])) * 32000)) }
    try d.write(to: url)
}

/// A lower, falling version of the stop sound, played twice, for when something goes wrong.
func trouble(_ stop: Sound) -> Sound {
    let slow = 1.33
    var out = Sound(repeating: 0, count: Int(Double(stop.count) * slow) + Int(0.14 * rate))
    for (k, at) in [0, Int(0.14 * rate)].enumerated() {
        for i in 0..<Int(Double(stop.count - 1) * slow) { let x = Double(i) / slow, j = Int(x), f = x - Double(j); out[at + i] += (stop[j] * (1 - f) + stop[min(j + 1, stop.count - 1)] * f) * (k == 0 ? 0.75 : 1) }
    }
    return out
}
/// The app can only turn sounds down, so it gets louder files than the web page.
let louder = CommandLine.arguments.contains("--app") ? 1.75 : 1.0

let folder = URL(filePath: CommandLine.arguments[1])
for (name, length, amount, make) in all {
    for kind in ["start", "stop", "error"] {
        var dry = blank(length)
        make(&dry, kind == "start")
        if kind == "error" { dry = trouble(dry) }
        var l = room(dry, amount, seed: 1234567), r = room(dry, amount, seed: 7654321)
        // Equal loudness: match the loudest 40 ms, with a ceiling on the peak.
        let w = Int(0.04 * rate)
        let loudest = stride(from: 0, to: l.count - w, by: w / 4).map { s in (l[s..<s + w].reduce(0) { $0 + $1 * $1 } / Double(w)).squareRoot() }.max()!
        let peak = max(l.map(abs).max()!, r.map(abs).max()!), gain = min((softOnes.contains(name) ? 0.085 : 0.16) / loudest, 0.56 / peak) * louder
        for i in l.indices { let end = ease(Double(l.count - i) / (0.06 * rate)); l[i] *= gain * end; r[i] *= gain * end }
        try save(l, r, folder.appending(path: "\(name)-\(kind).wav"))
        print(name, kind, String(format: "peak %.2f loud %.3f", peak * gain, loudest * gain))
    }
}
