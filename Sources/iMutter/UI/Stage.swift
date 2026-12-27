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

/// Plays a short scene of text being typed and fixed, over and over.
struct LiveText: View {
    enum Beat { case type(String), become(String, marked: String = ""), wait(Double), clear }
    let beats: [Beat]
    var size: CGFloat = 24
    var weight = Font.Weight.medium
    var color = deep
    var alignment = TextAlignment.leading
    @State private var text = ""
    @State private var mark = ""
    @State private var showsCaret = true

    var body: some View {
        var shown = AttributedString(text)
        if !mark.isEmpty, let range = shown.range(of: mark) { shown[range].foregroundColor = accent }
        return (Text(shown) + Text("\u{2009}|").foregroundStyle(showsCaret ? accent : .clear).fontWeight(.light))
            .font(.system(size: size, weight: weight)).tracking(-size * 0.012).foregroundStyle(color).multilineTextAlignment(alignment)
            .contentTransition(.opacity)
            .task { await play() }
            .task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(520)); showsCaret.toggle() } }
            .accessibilityElement().accessibilityLabel("Example of iMutter typing")
    }

    private func play() async {
        while !Task.isCancelled {
            for beat in beats {
                if Task.isCancelled { return }
                switch beat {
                case .type(let new):
                    // Words land one at a time, the way they do when dictating.
                    for word in new.split(separator: " ", omittingEmptySubsequences: false) {
                        withAnimation(.easeOut(duration: 0.16)) { text += (text.isEmpty || text.hasSuffix("\n") ? "" : " ") + word }
                        try? await Task.sleep(for: .milliseconds(120 + word.count * 22))
                        if Task.isCancelled { return }
                    }
                case .become(let new, let marked):
                    withAnimation(.easeInOut(duration: 0.4)) { text = new; mark = marked }
                    try? await Task.sleep(for: .milliseconds(900))
                    withAnimation(.easeOut(duration: 0.6)) { mark = "" }
                case .wait(let s): try? await Task.sleep(for: .seconds(s))
                case .clear: withAnimation(.easeOut(duration: 0.3)) { text = "" }; try? await Task.sleep(for: .milliseconds(450))
                }
            }
        }
    }
}

/// The bubble drifting across big words, so its glass has something to bend.
struct BubbleOverWords: View {
    var words: [String]
    var size: CGFloat = 170
    var type: CGFloat = 58
    var state = Dictation.State.listening
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var arrived = false
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(paused: calm)) { c in
                let t = calm ? 1 : c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                ZStack {
                    VStack(spacing: -type * 0.02) { ForEach(words, id: \.self) { Text($0) } }
                        .font(.system(size: type, weight: .bold)).tracking(-type * 0.03).foregroundStyle(deep).fixedSize()
                        .position(x: g.size.width / 2, y: g.size.height / 2)
                    BubblePreview(state: state, size: size)
                        .position(x: g.size.width * (0.5 + 0.27 * sin(t * 0.42)), y: g.size.height * (0.5 + 0.13 * sin(t * 0.63 + 1)) + (arrived ? 0 : g.size.height * 0.7))
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 1.6, bounce: 0.22)) { arrived = true } }
        .accessibilityHidden(true)
    }
}

/// A key like the ones on a Mac keyboard.
struct Keycap: View {
    let label: String
    var wide = false
    var isDown = false
    var body: some View {
        Text(label).font(.system(size: 17, weight: .medium)).foregroundStyle(isDown ? .white : deep)
            .frame(width: wide ? 190 : 62, height: 56)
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
    private static let sample = "Yeah, I’m almost there! Don’t start without me. What does Priya want at 8:15 PM?"
    private var text: String { style.apply(Self.sample, keeping: [], isFinal: true) }
    var body: some View {
        Group {
            if style.name == "Texting" {
                VStack(spacing: 10) {
                    Text("where are you??").foregroundStyle(deep).padding(.horizontal, 15).padding(.vertical, 10).background(.white, in: .rect(cornerRadius: 19)).frame(maxWidth: .infinity, alignment: .leading)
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
    var size: Choices.Size
    var body: some View {
        GeometryReader { g in
            let bubble: CGFloat = switch size { case .small: 38; case .medium: 50; case .large: 68 }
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
                BubblePreview(state: .listening, size: bubble).id("\(bend)\(size)").allowsHitTesting(false).position(spot).animation(.spring(duration: 0.55, bounce: 0.25), value: corner)
            }.clipShape(.rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white, lineWidth: 5)).shadow(color: deep.opacity(0.2), radius: 20, y: 12)
        }
    }
}

/// The shape of a sound, drawn from the sound itself.
struct SoundStage: View {
    let style: Choices.Sounds
    var playedAt: Date?
    var tall: CGFloat = 130
    var body: some View {
        let bars = Self.bars(style)
        TimelineView(.animation(paused: playedAt == nil)) { c in
            let since = playedAt.map { c.date.timeIntervalSince($0) } ?? 9
            HStack(spacing: 5) {
                ForEach(bars.indices, id: \.self) { i in
                    let at = Double(i) / Double(bars.count) * 0.7, lit = max(0, 1 - abs(since - at) * 5)
                    Capsule().fill(style == .off ? deep.opacity(0.25) : accent.mix(with: .white, by: lit * 0.75)).frame(width: 6, height: 8 + bars[i] * tall * (1 + lit * 0.25))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.animation(.spring(duration: 0.45, bounce: 0.2), value: style).accessibilityHidden(true)
    }
    @MainActor private static var made: [Choices.Sounds: [Double]] = [:]
    @MainActor static func bars(_ style: Choices.Sounds) -> [Double] {
        if let done = made[style] { return done }
        let count = 30, sound = Chime.sound(.start, style), step = Int(0.5 * 44100) / count
        let out = style == .off ? [Double](repeating: 0, count: count) : (0..<count).map { i in Double(sound.dropFirst(i * step).prefix(step).map { abs($0.0) }.max() ?? 0) / 0.6 }
        made[style] = out
        return out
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

/// Example scenes, shared by the setup guide and Settings.
@MainActor
enum Scenes {
    static let live: [LiveText.Beat] = [.type("Let’s meet Tuesday"), .wait(0.4), .type("wait, I meant Thursday"), .wait(0.25), .become("Let’s meet Thursday", marked: "Thursday"), .wait(1.8), .clear]
    static let waits: [LiveText.Beat] = [.wait(3), .become("Let’s meet Thursday"), .wait(2), .clear]
    static func fillers(_ f: CleanRules.Fillers) -> [LiveText.Beat] {
        let said = "Um, so I was, like, thinking we should, uh, go"
        return switch f {
        case .remove: [.type(said), .wait(0.3), .become("So I was thinking we should go", marked: "thinking"), .wait(2), .clear]
        default: [.type(said), .wait(2.6), .clear]
        }
    }
    static func editing(_ on: Bool) -> [LiveText.Beat] {
        on ? [.type("Bring the red folder"), .wait(0.5), .type("change red to blue"), .wait(0.3), .become("Bring the blue folder", marked: "blue"), .wait(1.4), .type("scratch that"), .wait(0.3), .clear]
           : [.type("Bring the red folder"), .wait(0.5), .type("change red to blue"), .wait(2), .clear]
    }
}
