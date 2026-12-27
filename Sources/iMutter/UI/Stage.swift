import SwiftUI

let deep = Color(red: 0.02, green: 0.17, blue: 0.42)

/// A slowly drifting blue sky. The bubble floats on it, with real words behind it to bend.
struct Sky: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { c in
            let t = calm ? 0 : c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
            func wave(_ speed: Double, _ start: Double) -> Float { Float(0.13 * sin(t * speed + start)) }
            let tones: [Int] = [0xE9F7FF, 0xC9EBFF, 0x9AD4FF, 0xBFE6FF, 0xF4FBFF, 0x8CCBFF, 0x7CC4FF, 0xA9DCFF, 0x4FA4FF]
            return MeshGradient(width: 3, height: 3, points: [
                .init(0, 0), .init(0.5 + wave(0.31, 0), 0), .init(1, 0),
                .init(0, 0.5 + wave(0.23, 1)), .init(0.5 + wave(0.37, 2), 0.5 + wave(0.29, 3)), .init(1, 0.5 + wave(0.27, 4)),
                .init(0, 1), .init(0.5 + wave(0.33, 5), 1), .init(1, 1),
            ], colors: tones.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) })
        }
    }
}

/// Something said out loud, and what gets typed.
struct Example: Equatable {
    var said: String, got: String
    /// The part of the result that was fixed.
    var mark = ""
}

/// How far into a repeating scene we are.
private struct Clock {
    let index: Int, time: Double
    init(_ now: Date, since start: Date, count: Int, length: Double) {
        let t = max(0, now.timeIntervalSince(start))
        index = Int(t / length)
        time = t.truncatingRemainder(dividingBy: length)
        _ = count
    }
}

private func ease(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }

/// Big quoted words. The bubble sweeps over them and leaves the typed result behind it.
struct QuoteShow: View {
    let examples: [Example]
    var bubble: CGFloat = 180
    var type: CGFloat = 56
    var state = Dictation.State.listening
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var start = Date()
    private let length = 6.2
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation) { c in
                let clock = Clock(c.date, since: start, count: examples.count, length: length), t = clock.time
                let example = examples[clock.index % examples.count], forward = clock.index % 2 == 0
                let sweep = ease((t - 2.1) / 1.5), across = forward ? sweep : 1 - sweep
                let edge = min(0.5, 0.56 * bubble / g.size.width), x = g.size.width * (edge + (1 - 2 * edge) * across)
                // The line starts behind the bubble and ends ahead of it, so nothing shows early or gets left over.
                let line = x + (across - 0.5) * (bubble * 1.12 + 60)
                let now = c.date.timeIntervalSince(start), y = g.size.height * 0.5 + 7 * sin(now * 1.3), leaving = 1 - ease((t - length + 0.35) / 0.35)
                ZStack {
                    said(example, t).mask { side(line, g.size.width, keepsRight: forward) }.opacity(calm && t > 2.6 ? 0 : 1)
                    got(example).opacity(leaving).mask { side(line, g.size.width, keepsRight: !forward) }.opacity(calm ? (t > 2.6 ? 1 : 0) : 1)
                    if !calm { BubblePreview(state: state, size: bubble).position(x: x, y: y) }
                }.frame(width: g.size.width, height: g.size.height)
            }
        }
        .accessibilityElement().accessibilityLabel(examples.map { "You say: \($0.said). It types: \($0.got)" }.joined(separator: ". "))
    }

    private func said(_ e: Example, _ t: Double) -> some View {
        let words = ("“" + e.said + "”").components(separatedBy: " ")
        var out = AttributedString()
        for (i, word) in words.enumerated() {
            var piece = AttributedString((i == 0 ? "" : " ") + word)
            piece.foregroundColor = deep.opacity(0.66 * ease((t - Double(i) * 1.5 / Double(words.count)) / 0.28))
            out += piece
        }
        return Text(out).font(.system(size: type * 0.8, weight: .medium)).tracking(-type * 0.02).multilineTextAlignment(.center).lineSpacing(-2).padding(.horizontal, 40)
    }
    private func got(_ e: Example) -> some View {
        Text(e.got).font(.system(size: type * 1.08, weight: .bold)).tracking(-type * 0.032).foregroundStyle(deep).multilineTextAlignment(.center).padding(.horizontal, 40)
    }
    /// Shows only what's on one side of a line that travels under the bubble.
    private func side(_ at: CGFloat, _ width: CGFloat, keepsRight: Bool) -> some View {
        Rectangle().padding(.horizontal, -24).offset(x: keepsRight ? at + 24 : at - width - 24).blur(radius: 7)
    }
}

/// Words lighting up as they're said, with the page filling in to match.
struct SpokenShow<Page: View>: View {
    let examples: [Example]
    /// The page fills in while talking, instead of at the end.
    var follows = true
    var quoteSize: CGFloat = 19
    var typeSize: CGFloat = 23
    var alignment = HorizontalAlignment.leading
    @ViewBuilder var page: (AnyView) -> Page
    @State private var start = Date()
    var body: some View {
        TimelineView(.periodic(from: start, by: 1 / 30)) { c in
            let longest = examples.map { $0.said.split(separator: " ").count }.max() ?? 1, step = 0.27, length = Double(longest) * step + 3.6
            let clock = Clock(c.date, since: start, count: examples.count, length: length), e = examples[clock.index % examples.count]
            let words = e.said.split(separator: " ").map(String.init), landed = min(words.count, Int(clock.time / step)), end = Double(words.count) * step + 0.55
            let isDone = clock.time > end, fade = 1 - ease((clock.time - length + 0.3) / 0.3)
            VStack(alignment: alignment, spacing: quoteSize * 0.95) {
                quote(words, landed).opacity(fade)
                page(AnyView(result(e, isDone ? e.got : follows ? words.prefix(landed).joined(separator: " ") : "", since: clock.time - end, caret: Int(clock.time * 2) % 2 == 0).opacity(fade)))
            }
        }.accessibilityElement().accessibilityLabel(examples.map { "You say: \($0.said). It types: \($0.got)" }.joined(separator: ". "))
    }
    private func quote(_ words: [String], _ landed: Int) -> some View {
        var out = AttributedString("“")
        out.foregroundColor = deep
        for (i, w) in words.enumerated() { var p = AttributedString((i == 0 ? "" : " ") + w + (i == words.count - 1 ? "”" : "")); p.foregroundColor = deep.opacity(i < landed ? 1 : 0.38); out += p }
        return Text(out).font(.system(size: quoteSize, weight: .medium)).fixedSize(horizontal: false, vertical: true)
    }
    private func result(_ e: Example, _ text: String, since: Double, caret: Bool) -> some View {
        var shown = AttributedString(text)
        if since > 0, !e.mark.isEmpty, let r = shown.range(of: e.mark) { shown[r].foregroundColor = accent }
        return (Text(shown) + Text("\u{2009}|").foregroundStyle(caret ? accent : .clear).fontWeight(.light)).font(.system(size: typeSize, weight: .semibold)).tracking(-typeSize * 0.012).foregroundStyle(deep)
    }
}

/// A key like the ones on a Mac keyboard.
struct Keycap: View {
    let label: String
    var wide = false
    var isDown = false
    var body: some View {
        Text(label).font(.system(size: 17, weight: .medium)).foregroundStyle(isDown ? .white : deep)
            .padding(.horizontal, 14).frame(minWidth: wide ? 170 : 62, minHeight: 56)
            .background(isDown ? accent : .white, in: .rect(cornerRadius: 13))
            .shadow(color: deep.opacity(isDown ? 0.12 : 0.24), radius: isDown ? 2 : 7, y: isDown ? 1 : 5)
            .offset(y: isDown ? 3 : 0).animation(.spring(duration: 0.25, bounce: 0.3), value: isDown)
    }
}

/// A sheet of paper, like a note or an email, on the sky.
struct Sheet<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { content.padding(20).frame(maxWidth: .infinity, alignment: .topLeading).background(.white, in: .rect(cornerRadius: 18)).shadow(color: deep.opacity(0.16), radius: 22, y: 12) }
}

/// Shows a message the way it would look in each kind of app.
struct StyleStage: View {
    let style: WritingStyle
    var asks = "where are you??"
    var sample = "Yeah, I’m almost there! Don’t start without me. What does Priya want at 8:15 PM?"
    private var text: String { style.apply(sample, keeping: [], isFinal: true) }
    var body: some View {
        Group {
            if style.name == "Texting" {
                VStack(spacing: 10) {
                    Text(asks).foregroundStyle(deep).padding(.horizontal, 15).padding(.vertical, 10).background(.white, in: .rect(cornerRadius: 19)).frame(maxWidth: .infinity, alignment: .leading)
                    Text(text).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 10).background(accent, in: .rect(cornerRadius: 19)).frame(maxWidth: 270, alignment: .trailing).frame(maxWidth: .infinity, alignment: .trailing)
                }.font(.system(size: 16))
            } else {
                Sheet {
                    VStack(alignment: .leading, spacing: 11) {
                        Text(style.name == "Email" ? "Re: Tonight" : "Untitled").font(.system(size: 17, weight: .semibold))
                        Rectangle().fill(deep.opacity(0.12)).frame(height: 1)
                        Text(text).font(.system(size: 15.5)).lineSpacing(3)
                    }.foregroundStyle(deep)
                }
            }
        }.contentTransition(.opacity).animation(.easeOut(duration: 0.25), value: text).padding(30)
    }
}

/// A little Mac screen. Click a corner to put the bubble there.
struct DesktopStage: View {
    @Binding var corner: Choices.Corner
    var bend: Choices.Bend
    var size: Double
    var body: some View {
        GeometryReader { g in
            let bubble = CGFloat(20 + size * 0.75)
            let w = g.size.width, h = g.size.height, edge = bubble * 0.5 + 16
            let spot: CGPoint = switch corner { case .bottomRight: .init(x: w - edge, y: h - edge); case .bottomLeft: .init(x: edge, y: h - edge); case .topRight: .init(x: w - edge, y: edge + 14); case .topLeft: .init(x: edge, y: edge + 14); case .typing: .init(x: w * 0.27 - 4, y: h * 0.56) }
            ZStack {
                Sky()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) { ForEach(0..<3) { _ in Circle().fill(deep.opacity(0.16)).frame(width: 8) } }
                    Text("Notes for Friday").font(.system(size: 14, weight: .semibold)).padding(.top, 4)
                    Text("Bring the blue folder and ask about the trip. The bus leaves at eight, so be there early.").font(.system(size: 12.5)).lineSpacing(3)
                    Spacer(minLength: 0)
                }.foregroundStyle(deep).padding(14).frame(width: w * 0.62, height: h * 0.66, alignment: .topLeading).background(.white.opacity(0.92), in: .rect(cornerRadius: 12)).shadow(color: deep.opacity(0.16), radius: 14, y: 8)
                Rectangle().fill(.white.opacity(0.5)).frame(height: 15).frame(maxHeight: .infinity, alignment: .top)
                ForEach(Choices.Corner.allCases.filter { $0 != .typing }, id: \.self) { c in
                    let right = c == .bottomRight || c == .topRight, bottom = c == .bottomRight || c == .bottomLeft
                    Button { corner = c } label: { Circle().strokeBorder(deep.opacity(corner == c ? 0 : 0.35), style: .init(lineWidth: 1.5, dash: [4, 4])).frame(width: 30).frame(width: 70, height: 70).contentShape(.rect) }
                        .buttonStyle(.plain).accessibilityLabel(c.rawValue).position(x: right ? w - 38 : 38, y: bottom ? h - 38 : 48)
                }
                BubblePreview(state: .listening, size: bubble).id(bend).allowsHitTesting(false).position(spot).animation(.spring(duration: 0.55, bounce: 0.25), value: corner)
            }.clipShape(.rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white, lineWidth: 5)).shadow(color: deep.opacity(0.2), radius: 20, y: 12)
        }
    }
}

/// The shape of a sound, drawn from the sound itself, with its volume underneath.
struct SoundStage: View {
    @Binding var c: Choices
    @Binding var playedAt: Date?
    var tall: CGFloat = 130
    var body: some View {
        let bars = Chime.shape(c.sounds), loud = c.volume(c.sounds)
        VStack(spacing: tall * 0.2) {
            TimelineView(.animation(paused: playedAt == nil)) { time in
                let since = playedAt.map { time.date.timeIntervalSince($0) } ?? 9
                HStack(spacing: 5) {
                    ForEach(bars.indices, id: \.self) { i in
                        let at = Double(i) / Double(bars.count) * 0.45, lit = max(0, 1 - abs(since - at) * 6)
                        Capsule().fill(c.sounds == .off ? deep.opacity(0.25) : accent.mix(with: .white, by: lit * 0.75)).frame(width: 6, height: 7 + bars[i] * tall * (0.35 + 0.65 * loud) * (1 + lit * 0.2))
                    }
                }.frame(height: tall + 14)
            }.accessibilityHidden(true)
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill").accessibilityHidden(true)
                Slider(value: Binding { c.volume(c.sounds) } set: { c.volumes[c.sounds.rawValue] = $0 }, in: 0...1) { Text("Volume of \(c.sounds.rawValue)") } onEditingChanged: { if !$0 { Chime.play(.start, as: c.sounds); playedAt = Date() } }.labelsHidden()
                Text(loud, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 40, alignment: .trailing)
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(deep).padding(.horizontal, 17).frame(width: 300, height: 42).background(.white, in: .capsule).shadow(color: deep.opacity(0.14), radius: 9, y: 4)
                .opacity(c.sounds == .off ? 0.4 : 1).disabled(c.sounds == .off)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).animation(.spring(duration: 0.45, bounce: 0.2), value: c.sounds).environment(\.colorScheme, .light)
    }
}

/// The rule for pausing music, shown both ways.
struct MusicStage: View {
    let isOn: Bool
    var body: some View {
        VStack(spacing: 14) {
            card("Playing out loud", "speaker.wave.3.fill", pauses: isOn)
            card("Headphones in", "headphones", pauses: false)
        }.padding(34).accessibilityElement(children: .combine)
    }
    private func card(_ title: String, _ icon: String, pauses: Bool) -> some View {
        Sheet {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 25, weight: .medium)).foregroundStyle(accent).frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    Text(pauses ? "Pauses, then picks back up" : "Keeps playing").font(.system(size: 14)).opacity(0.8)
                }
                Spacer(minLength: 0)
                Image(systemName: pauses ? "pause.fill" : "play.fill").font(.system(size: 17)).foregroundStyle(.white).frame(width: 42, height: 42).background(pauses ? deep : accent, in: .circle).contentTransition(.symbolEffect(.replace))
            }.foregroundStyle(deep)
        }.animation(.easeOut(duration: 0.25), value: pauses)
    }
}

/// Example lines, shared by the setup guide and Settings.
enum Scenes {
    static let hello = [Example(said: "um, let’s meet Tuesday, wait, I meant Thursday", got: "Let’s meet Thursday."), Example(said: "that was so good, fire emoji", got: "That was so good 🔥"), Example(said: "can you, like, call me at seven thirty PM", got: "Can you call me at 7:30 PM?")]
    static let models = [Example(said: "the red one, no, blue", got: "The blue one."), Example(said: "x squared plus three", got: "x² + 3")]
    static let privacy = [Example(said: "is anyone else hearing this", got: "Just your Mac."), Example(said: "so where does it all go", got: "Nowhere.")]
    static let done = [Example(said: "okay, um, I think I’m, like, ready", got: "I’m ready!")]
    static let bubble = [Example(said: "um, see you Friday", got: "See you Friday."), Example(said: "love it, heart emoji", got: "Love it ❤️")]
    static let live = [Example(said: "Let’s meet Tuesday, wait, I meant Thursday", got: "Let’s meet Thursday.", mark: "Thursday"), Example(said: "Bring chips, no, actually, salsa", got: "Bring salsa.", mark: "salsa")]
    static let plain = live.map { Example(said: $0.said, got: $0.said + ".") }
    static func fillers(_ f: CleanRules.Fillers) -> [Example] {
        let said = "Um, so I was, like, thinking we should, uh, go"
        return [Example(said: said, got: f == .remove ? "So I was thinking we should go." : f == .few ? "So I was, like, thinking we should go." : said + ".", mark: f == .few ? "like," : "")]
    }
    static func editing(_ on: Bool) -> [Example] {
        let said = ["Bring the red folder. Change red to blue", "See you at six. Scratch that. See you at seven"]
        return on ? [Example(said: said[0], got: "Bring the blue folder.", mark: "blue"), Example(said: said[1], got: "See you at seven.", mark: "seven")] : said.map { Example(said: $0, got: $0 + ".") }
    }
}
