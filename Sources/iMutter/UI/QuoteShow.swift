import SwiftUI

/// Something said out loud, cleaned up by the bubble. It glides over the sentence and swallows the parts that
/// don't belong, then the words that are left slide together into what gets typed.
struct QuoteShow: View {
    let examples: [Example]
    var bubble: CGFloat = 180
    var type: CGFloat = 56
    var state = Dictation.State.listening
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var start = Date()
    @State private var plans = Plans()

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation) { c in
                let scenes = plans.get(examples, g.size, bubble, type), total = scenes.map(\.length).reduce(0, +)
                let now = max(0, c.date.timeIntervalSince(start)), (index, t) = Self.place(now, scenes, total)
                let scene = scenes[index % scenes.count], forward = index % 2 == 0
                let spot = scene.bubble(at: t, forward: forward, size: g.size)
                ZStack {
                    ForEach(scene.words) { word in
                        let look = calm ? scene.still(word, t) : scene.look(word, t, forward: forward, bubble: spot, size: g.size)
                        if look.scale > 0.01, look.strength > 0.01 {
                            Text(look.isFinal ? word.got : word.said).font(.system(size: type, weight: .bold)).tracking(-type * 0.03).fixedSize()
                                .foregroundStyle(deep.opacity(look.strength)).scaleEffect(look.scale).position(look.at)
                        }
                    }
                    if !calm { BubblePreview(state: state, size: bubble).position(x: spot.x, y: spot.y + 5 * sin(now * 1.4)) }
                }.frame(width: g.size.width, height: g.size.height)
            }
        }
        .accessibilityElement().accessibilityLabel(examples.map { "You say: \($0.said). It types: \($0.got)" }.joined(separator: ". "))
    }

    private static func place(_ now: Double, _ scenes: [Scene], _ total: Double) -> (Int, Double) {
        var index = Int(now / total) * scenes.count, t = now.truncatingRemainder(dividingBy: total)
        for s in scenes { if t < s.length { break }; t -= s.length; index += 1 }
        return (index, t)
    }

    /// Working out where every word goes is only done once for each size.
    private final class Plans {
        private var key = "", made: [Scene] = []
        func get(_ examples: [Example], _ size: CGSize, _ bubble: CGFloat, _ type: CGFloat) -> [Scene] {
            let new = "\(size)\(bubble)\(type)" + examples.map { $0.said + $0.got }.joined()
            if new != key { key = new; made = examples.map { Scene($0, size, bubble, type) } }
            return made
        }
    }
}

private func smooth(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
/// Arrives a little too far, then settles.
private func springy(_ x: Double) -> Double { x <= 0 ? 0 : x >= 1.6 ? 1 : 1 - exp(-5.2 * x) * cos(7.4 * x) }

private struct Word: Identifiable {
    let id: Int
    var said = "", got = ""
    /// Where it's said and where it ends up. Nil when it isn't part of that line.
    var from: CGPoint?, to: CGPoint?
    var landsAt = 0.0
}

private struct Pose { var at: CGPoint, scale: Double, strength: Double, isFinal: Bool }

private struct Scene {
    var words: [Word] = []
    var sweepAt = 0.0, length = 0.0
    let sweep = 1.75, small = 0.74
    private let rest: CGPoint, middle: Double, radius: Double

    init(_ e: Example, _ size: CGSize, _ bubble: CGFloat, _ type: CGFloat) {
        let said = e.said.split(separator: " ").map(String.init), got = e.got.split(separator: " ").map(String.init)
        // With enough room the bubble waits beside the words, otherwise above them.
        let isWide = size.width > bubble * 4.5, side = isWide ? size.width - bubble * 2.34 - 24 : size.width - 56
        var quoted = said
        quoted[0] = "“" + quoted[0]
        quoted[quoted.count - 1] += "”"
        let a = Self.lay(quoted, type * small, side, size), b = Self.lay(got, type, size.width - 48, size)
        let pairs = Self.shared(said, got)
        var clock = 0.3
        for i in said.indices {
            let j = pairs[i]
            words.append(Word(id: i, said: quoted[i], got: j.map { got[$0] } ?? "", from: a[i], to: j.map { b[$0] }, landsAt: clock))
            clock += said[i].hasSuffix(",") ? 0.33 : 0.15
        }
        for j in got.indices where !pairs.values.contains(j) { words.append(Word(id: 100 + j, got: got[j], to: b[j])) }
        sweepAt = clock + 0.35
        length = sweepAt + sweep + 2.5
        middle = size.height / 2
        radius = bubble / 2
        let top: CGFloat = (a.map(\.y).min() ?? size.height / 2) - type * 0.5
        rest = .init(x: bubble / 2 + bubble * 0.17, y: isWide ? size.height / 2 : max(bubble / 2 + 8, top - bubble * 0.52))
    }

    /// Centers words in lines.
    private static func lay(_ words: [String], _ type: CGFloat, _ width: CGFloat, _ size: CGSize) -> [CGPoint] {
        let look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: type, weight: .bold), .kern: -type * 0.03]
        let wide = words.map { ($0 as NSString).size(withAttributes: look).width }, space = type * 0.23
        var lines: [[Int]] = [[]], used: CGFloat = 0
        for i in words.indices {
            if !lines[lines.count - 1].isEmpty, used + wide[i] > width { lines.append([]); used = 0 }
            lines[lines.count - 1].append(i)
            used += wide[i] + space
        }
        var out = [CGPoint](repeating: .zero, count: words.count)
        for (n, line) in lines.enumerated() {
            var x = size.width / 2 - (line.map { wide[$0] }.reduce(0, +) + space * CGFloat(line.count - 1)) / 2
            let y = size.height / 2 + (CGFloat(n) - CGFloat(lines.count - 1) / 2) * type * 1.18
            for i in line { out[i] = .init(x: x + wide[i] / 2, y: y); x += wide[i] + space }
        }
        return out
    }

    /// Words found in both lines, in order. When there's a choice, the later one was meant.
    private static func shared(_ a: [String], _ b: [String]) -> [Int: Int] {
        func bare(_ s: String) -> String { Phrase.bare(s) }
        var best = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in a.indices { for j in b.indices { best[i + 1][j + 1] = !bare(a[i]).isEmpty && bare(a[i]) == bare(b[j]) ? best[i][j] + 1 : max(best[i][j + 1], best[i + 1][j]) } }
        var out: [Int: Int] = [:], i = a.count, j = b.count
        while i > 0, j > 0 {
            if !bare(a[i - 1]).isEmpty, bare(a[i - 1]) == bare(b[j - 1]) { out[i - 1] = j - 1; i -= 1; j -= 1 } else if best[i - 1][j] >= best[i][j - 1] { i -= 1 } else { j -= 1 }
        }
        return out
    }

    func bubble(at t: Double, forward: Bool, size: CGSize) -> CGPoint {
        let part = smooth((t - sweepAt) / sweep), across = forward ? part : 1 - part
        // It dips onto the words on its way across.
        return .init(x: rest.x + (size.width - 2 * rest.x) * across, y: middle + (rest.y - middle) * pow(abs(2 * across - 1), 2.4) - sin(part * .pi) * 6)
    }

    /// When the middle of the bubble gets to a point.
    private func reaches(_ x: Double, forward: Bool, _ width: Double) -> Double {
        let way = max(width - 2 * rest.x, 1), a = min(max((forward ? x - rest.x : width - rest.x - x) / way, 0), 1)
        return sweepAt + sweep * (0.5 - sin(asin(1 - 2 * a) / 3))
    }

    func look(_ w: Word, _ t: Double, forward: Bool, bubble: CGPoint, size: CGSize) -> Pose {
        let leave = smooth((t - length + 0.34) / 0.3), settle = sweepAt + sweep * 0.7
        guard let from = w.from else {
            // Something new, like an emoji, pops out of the bubble.
            let to = w.to!, k = springy((t - max(reaches(to.x, forward: forward, size.width) + 0.12, settle + 0.1)) / 0.62)
            return .init(at: .init(x: to.x, y: to.y - 20 * leave), scale: k * (1 - 0.1 * leave), strength: 1 - leave, isFinal: true)
        }
        let land = smooth((t - w.landsAt) / 0.24), hit = reaches(from.x, forward: forward, size.width)
        guard let to = w.to else {
            // Pulled into the bubble, faster and faster.
            let k = min(max((t - hit + 0.2) / 0.42, 0), 1), pull = k * k
            let x: Double = from.x + (bubble.x - from.x) * pull
            let y: Double = from.y + 12 * (1 - land) + (bubble.y - from.y) * pull
            let scale: Double = small * (0.92 + 0.08 * land) * (1 - pull * k)
            return .init(at: .init(x: x, y: y), scale: scale, strength: 0.62 * land, isFinal: false)
        }
        // Stays, and slides to its place once the gaps are empty.
        let k = springy((t - max(hit + 0.12, settle)) / 0.85), sure = smooth((t - hit + 0.08) / 0.3)
        let x: Double = from.x + (to.x - from.x) * k
        let y: Double = from.y + 12 * (1 - land) + (to.y - from.y) * k - 20 * leave
        let scale: Double = (small + (1 - small) * k) * (0.92 + 0.08 * land) * (1 - 0.1 * leave)
        let strength: Double = (0.62 + 0.38 * sure) * land * (1 - leave)
        return .init(at: .init(x: x, y: y), scale: scale, strength: strength, isFinal: k > 0.3)
    }

    /// Without motion: the quote, then the result in its place.
    func still(_ w: Word, _ t: Double) -> Pose {
        let change = smooth((t - sweepAt - 0.4) / 0.3), isFinal = change > 0.5
        let show = isFinal ? change * 2 - 1 : 1 - change * 2
        guard let at = isFinal ? w.to : w.from else { return .init(at: .zero, scale: 0, strength: 0, isFinal: isFinal) }
        return .init(at: at, scale: isFinal ? 1 : small, strength: show * (isFinal ? 1 : 0.62), isFinal: isFinal)
    }
}
