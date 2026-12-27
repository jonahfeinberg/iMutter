// Draws the app icon: an "i" whose dot is a clear bubble that bends what's behind it.
// Run: swift logo/make-logo.swift logo/iMutter.icon/Assets/art.png
import AppKit
import simd

typealias C = SIMD3<Double>
func hex(_ v: Int) -> C { C(Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255)) / 255 }
func mix(_ a: C, _ b: C, _ t: Double) -> C { a + (b - a) * min(max(t, 0), 1) }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
/// Distance to the edge of the stem, negative inside.
func stem(_ p: SIMD2<Double>) -> Double {
    let c = SIMD2(512.0, 728.0), half = SIMD2(86.0, 162.0), r = 86.0
    let q = simd_abs(p - c) - half + SIMD2(repeating: r)
    return simd_length(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - r
}
func sky(_ p: SIMD2<Double>) -> C {
    var c = mix(hex(0x8FDBFF), hex(0x0B63FF), smooth(-60, 1040, p.y + (p.x - 512) * 0.22))
    c = mix(c, hex(0xE4F7FF), 0.85 * exp(-simd_length_squared((p - SIMD2(180, 40)) / SIMD2(430, 300))))
    c = mix(c, hex(0x35D0FF), 0.55 * exp(-simd_length_squared((p - SIMD2(960, 900)) / SIMD2(330, 330))))
    return c
}
func scene(_ p: SIMD2<Double>) -> C {
    var c = sky(p)
    let shadow = stem(p - SIMD2(0, 26))
    c = mix(c, hex(0x0236A8), 0.34 * (1 - smooth(-40, 70, shadow)))
    let d = stem(p)
    let white = mix(hex(0xFFFFFF), hex(0xD9EDFF), smooth(560, 930, p.y))
    return mix(c, white, 1 - smooth(-0.8, 0.8, d))
}
let center = SIMD2(512.0, 314.0), radius = 186.0
func color(_ p: SIMD2<Double>) -> C {
    var c = scene(p)
    let d = p - center, r = simd_length(d) / radius
    // Soft shadow the bubble casts.
    let s = simd_length(p - center - SIMD2(0, 34)) / radius
    c = mix(c, hex(0x0236A8), 0.22 * (1 - smooth(0.8, 1.24, s)) * smooth(0.99, 1.0, r))
    guard r < 1.004 else { return c }
    let n = SIMD2(d.x, d.y) / radius
    // Bends more toward the edge.
    let bend = 0.82 + 0.75 * pow(min(r, 1), 6)
    var g = scene(center + d * bend)
    g = mix(g, hex(0xFFFFFF), 0.10)
    let rim = pow(min(r, 1), 9)
    g = mix(g, hex(0x0A4BE0), 0.38 * rim * smooth(-0.7, 0.9, -n.y * 0.5 - n.x * 0.2 + 0.2))
    // Light gathers at the lower right, opposite the lamp.
    let low = max(0, simd_dot(simd_normalize(n + SIMD2(1e-6, 0)), simd_normalize(SIMD2(0.55, 0.85))))
    g = mix(g, hex(0xFFFFFF), 0.75 * pow(low, 4) * smooth(0.66, 0.97, r) * (1 - 0.5 * smooth(0.97, 1, r)))
    let high = max(0, simd_dot(simd_normalize(n + SIMD2(1e-6, 0)), simd_normalize(SIMD2(-0.6, -0.8))))
    g = mix(g, hex(0xFFFFFF), 0.95 * pow(high, 2) * smooth(0.945, 0.985, r))
    g = mix(g, hex(0xFFFFFF), 0.45 * smooth(0.97, 0.995, r))
    // The lamp itself, curved along the edge.
    let a = atan2(n.y, n.x) + 2.25, arc = SIMD2(a * 0.72 / 0.30, (r - 0.72) / 0.085)
    g = mix(g, hex(0xFFFFFF), 0.96 * (1 - smooth(0.72, 1.12, simd_length(arc))))
    g = mix(g, hex(0xFFFFFF), 0.9 * (1 - smooth(0.024, 0.036, simd_length(n - SIMD2(-0.735, -0.1)))))
    return mix(g, c, smooth(0.996, 1.004, r))
}
let size = 1024, half = 3
var bytes = [UInt8](repeating: 255, count: size * size * 4)
bytes.withUnsafeMutableBufferPointer { out in
    let out = UncheckedBox(out)
    DispatchQueue.concurrentPerform(iterations: size) { y in
        for x in 0..<size {
            var sum = C.zero
            for i in 0..<half { for j in 0..<half { sum += color(SIMD2(Double(x) + (Double(i) + 0.5) / Double(half), Double(y) + (Double(j) + 0.5) / Double(half))) } }
            let c = sum / Double(half * half)
            for k in 0..<3 { out.value[(y * size + x) * 4 + k] = UInt8(min(max(c[k], 0), 1) * 255 + 0.5) }
        }
    }
}
struct UncheckedBox: @unchecked Sendable { let value: UnsafeMutableBufferPointer<UInt8>; init(_ v: UnsafeMutableBufferPointer<UInt8>) { value = v } }
let context = CGContext(data: &bytes, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
