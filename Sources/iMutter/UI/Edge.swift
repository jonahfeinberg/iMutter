import AppKit
import SwiftUI

/// The black shape that grows out of the side of the screen. It meets the edge in two soft curves, so it looks poured from it.
struct EdgeShape: Shape {
    var side: Choices.Side
    /// How wide and tall it is, and how far down it starts when it's on the left or right.
    var wide: CGFloat, tall: CGFloat, top: CGFloat
    /// How much further out it reaches right now, with the voice.
    var swell: CGFloat = 0
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(wide, tall) } set { (wide, tall) = (newValue.first, newValue.second) } }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = max(0, wide + (side == .top ? 0 : swell)), h = max(0, tall + (side == .top ? swell : 0)), depth = side == .top ? h : w
        guard depth > 0.5, w > 1, h > 1 else { return p }
        let f = min(14, depth * 0.5), r = min(24, depth * 0.5, (side == .top ? w : h) * 0.5)
        if side == .top {
            let l = rect.midX - w / 2, e = rect.midX + w / 2, y = rect.minY
            p.move(to: .init(x: l - f, y: y))
            p.addQuadCurve(to: .init(x: l, y: y + f), control: .init(x: l, y: y))
            p.addLine(to: .init(x: l, y: y + h - r))
            p.addQuadCurve(to: .init(x: l + r, y: y + h), control: .init(x: l, y: y + h))
            p.addLine(to: .init(x: e - r, y: y + h))
            p.addQuadCurve(to: .init(x: e, y: y + h - r), control: .init(x: e, y: y + h))
            p.addLine(to: .init(x: e, y: y + f))
            p.addQuadCurve(to: .init(x: e + f, y: y), control: .init(x: e, y: y))
            p.closeSubpath()
            return p
        }
        // Drawn for the right side, and flipped for the left.
        let x = rect.maxX + 1, t = rect.minY + top, b = t + h
        p.move(to: .init(x: x, y: t - f))
        p.addQuadCurve(to: .init(x: x - f, y: t), control: .init(x: x, y: t))
        p.addLine(to: .init(x: x - w + r, y: t))
        p.addQuadCurve(to: .init(x: x - w, y: t + r), control: .init(x: x - w, y: t))
        p.addLine(to: .init(x: x - w, y: b - r))
        p.addQuadCurve(to: .init(x: x - w + r, y: b), control: .init(x: x - w, y: b))
        p.addLine(to: .init(x: x - f, y: b))
        p.addQuadCurve(to: .init(x: x, y: b + f), control: .init(x: x, y: b))
        p.closeSubpath()
        return side == .right ? p : p.applying(.init(translationX: rect.minX + rect.maxX, y: 0).scaledBy(x: -1, y: 1))
    }
}

/// Follows the voice smoothly, so nothing jumps between frames.
private final class Motion {
    var level = 0.0, last = 0.0
    func step(_ now: Double, _ loud: Double) {
        let d = min(max(now - last, 0), 0.05)
        last = now
        // Quick to rise, slow to settle.
        level += (loud - level) * min(d * (loud > level ? 16 : 7), 1)
    }
}

/// Four little bars that move with the voice. When nobody's talking they're just dots.
private struct VoiceBars: View {
    var size: CGFloat, isError: Bool, level: Double, now: Double
    var body: some View {
        let dot = size * 0.1
        ZStack {
            HStack(spacing: dot * 0.95) {
                ForEach(0..<4) { i in
                    let n = Double(i), wave = 0.62 + 0.38 * sin(now * (7.3 + n * 1.7) + n * 1.9), most = [0.62, 1, 0.84, 0.5][i]
                    Capsule().fill(.white).frame(width: dot, height: dot + size * 0.52 * most * wave * min(level * 1.25, 1))
                }
            }.opacity(isError ? 0 : 1)
            Image(systemName: "exclamationmark").font(.system(size: size * 0.44, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.45, blue: 0.42)).opacity(isError ? 1 : 0).scaleEffect(isError ? 1 : 0.4)
        }.frame(width: size * 0.72, height: size * 0.62).accessibilityHidden(true)
    }
}

/// Words side by side, wrapping onto new lines.
private struct WordFlow: Layout {
    var gap: CGFloat = 4, line: CGFloat = 3
    let most: CGFloat
    private func places(_ views: Subviews, _ most: CGFloat) -> (CGSize, [CGPoint]) {
        var at = CGPoint.zero, tall: CGFloat = 0, wide: CGFloat = 0, out: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.init(width: most, height: nil))
            if at.x > 0, at.x + s.width > most { at = .init(x: 0, y: at.y + tall + line); tall = 0 }
            out.append(at)
            at.x += s.width + gap
            wide = max(wide, at.x - gap)
            tall = max(tall, s.height)
        }
        return (.init(width: wide, height: views.isEmpty ? 0 : at.y + tall), out)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(subviews, most).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, places(subviews, most).1) { v.place(at: .init(x: b.minX + p.x, y: b.minY + p.y), proposal: .init(width: most, height: nil)) }
    }
}

/// The black shape with the sound bars in it, and words under them.
struct EdgeCard: View {
    var side = Choices.Side.right
    var isOn = true
    var isError = false
    var size: CGFloat = 40
    var title = ""
    var text = ""
    var button: String?
    /// Long text shows its end while talking, and its start in messages.
    var showsEnd = false
    /// How far down it starts, or how tall the notch is.
    var top: CGFloat = 40
    var widest: CGFloat = 216
    var level: () -> Double = { 0.1 }
    var action: () -> Void = {}
    /// The mouse is on it, so it leans out a little.
    var isOver = false
    /// What a click anywhere on the black does. Nil for pictures of it.
    var open: (() -> Void)?
    /// Where the black part is, for clicks.
    var onFrame: (CGRect) -> Void = { _ in }
    /// How big the words would be at the normal size, so changing the size moves everything at once.
    @State private var natural = CGSize.zero
    private var measured: CGSize { .init(width: natural.width * zoom, height: natural.height * zoom) }
    @State private var motion = Motion()
    @GestureState private var isPressed = false
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Word: Identifiable, Equatable { let id: String, text: String }
    private var words: [Word] {
        let all = text.split { $0.isWhitespace }.map(String.init)
        // Only the last bit fits, so there's no need to lay out an hour of talking.
        let from = showsEnd ? max(0, (all.count / 50 - 1) * 50) : 0, to = showsEnd ? all.count : min(all.count, 26)
        return all[from..<to].enumerated().map { Word(id: "\(from + $0.offset) \($0.element)", text: $0.element + (!showsEnd && $0.offset == 25 && all.count > 26 ? "…" : "")) }
    }
    private var hasText: Bool { !title.isEmpty || !words.isEmpty || button != nil }
    /// Words grow with the shape, a little slower so small ones can still be read.
    static func zoom(_ size: CGFloat) -> CGFloat { 1 + (size / 40 - 1) * 0.7 }
    private var zoom: CGFloat { Self.zoom(size) }
    private var most: CGFloat { 73 * zoom }

    var body: some View {
        let bare = size * 0.62 + 20, thin = size * 0.72 + 38, words = words, textTall = hasText ? min(measured.height, most + (button == nil ? 0 : 42 * zoom) + (title.isEmpty ? 0 : 20 * zoom)) : 0
        let lean: CGFloat = !isOn || !isOver || calm ? 0 : isPressed ? 3 : 11
        let wide = lean + (!isOn ? (side == .top ? thin : 0) : max(side == .top ? thin + 26 : thin, hasText ? measured.width + 34 * zoom : 0))
        let notch = side == .top ? top : 0
        let tall = !isOn && side == .top ? 0 : notch + bare + (hasText && isOn ? textTall + 14 * zoom : 0) + lean * 0.6
        GeometryReader { g in
            let start = side == .top ? 0 : top, middle = side == .top ? g.size.width / 2 : side == .right ? g.size.width - wide / 2 : wide / 2
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(paused: !isOn)) { time in
                    let now = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
                    let _ = motion.step(now, isOn && !isError ? level() : 0)
                    ZStack(alignment: .topLeading) {
                        EdgeShape(side: side, wide: wide, tall: tall, top: start, swell: calm || !isOn ? 0 : motion.level * size * 0.12).fill(Color(white: isOver && isOn ? (isPressed ? 0.24 : 0.16) : 0))
                        VoiceBars(size: size, isError: isError, level: motion.level, now: calm ? 0 : now)
                            .scaleEffect(isOn ? 1 + lean * 0.016 : 0.2).opacity(isOn ? 1 : 0)
                            .position(x: middle, y: start + notch + bare / 2 + lean * 0.2)
                    }
                }
                if let open {
                    EdgeShape(side: side, wide: wide, tall: tall, top: start).fill(.clear).contentShape(EdgeShape(side: side, wide: wide, tall: tall, top: start))
                        .gesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, on, _ in on = true }.onEnded { if abs($0.translation.width) < 12, abs($0.translation.height) < 12 { open() } })
                        .accessibilityElement().accessibilityLabel("iMutter").accessibilityHint("Opens iMutter").accessibilityAddTraits(.isButton).accessibilityAction { open() }
                }
                VStack(alignment: .leading, spacing: 5) {
                    if !title.isEmpty { Text(title).font(.system(size: 11.5 * zoom, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).allowsHitTesting(false).transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.08)))) }
                    if !words.isEmpty {
                        WordFlow(gap: 4 * zoom, line: 3 * zoom, most: widest * zoom) { ForEach(words) { Text($0.text).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)).animation(.smooth(duration: 0.3).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.08)))) } }
                            .font(.system(size: 13.5 * zoom, weight: .medium)).foregroundStyle(.white)
                            .frame(maxHeight: most, alignment: showsEnd ? .bottom : .top).fixedSize(horizontal: false, vertical: true).clipped().allowsHitTesting(false)
                    }
                    if let button {
                        Button(action: action) { Text(button).font(.system(size: 12.5 * zoom, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 13 * zoom).frame(height: 28 * zoom).background(.white.opacity(0.18), in: .capsule).contentShape(.capsule) }
                            .buttonStyle(.plain).padding(.top, 4).transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.08))))
                    }
                }
                .fixedSize().allowsHitTesting(button != nil)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { let new = CGSize(width: $0.width / zoom, height: $0.height / zoom); if abs(new.width - natural.width) > 1.5 || abs(new.height - natural.height) > 1.5 { natural = new } }
                .frame(height: textTall, alignment: .top)
                .geometryGroup()
                .opacity(isOn && hasText ? 1 : 0)
                .position(x: middle, y: start + notch + bare + textTall / 2 - 1 + lean * 0.3)
                // Words never leave the black.
                .mask { EdgeShape(side: side, wide: wide, tall: tall, top: start) }
            }
            .opacity(calm && !isOn ? 0 : 1)
            .onChange(of: [wide, tall, middle], initial: true) { onFrame(.init(x: middle - wide / 2, y: start, width: wide, height: tall)) }
        }
        .animation(calm ? .easeOut(duration: 0.2) : isOn ? .spring(duration: 0.5, bounce: 0.24) : .spring(duration: 0.42, bounce: 0), value: isOn)
        .animation(.spring(duration: 0.34, bounce: 0.3), value: isOver)
        .animation(.spring(duration: 0.2, bounce: 0.2), value: isPressed)
        .animation(calm ? nil : .spring(duration: 0.42, bounce: 0.12), value: natural)
        .animation(.smooth(duration: 0.28), value: words)
        .animation(.smooth(duration: 0.28), value: button)
        .animation(.smooth(duration: 0.28), value: isError)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }
}

/// What the black shape shows right now.
@MainActor @Observable
final class EdgeModel {
    var side = Choices.Side.right
    var isOn = false
    var isError = false
    var isOver = false
    var size: CGFloat = 40
    var title = ""
    var text = ""
    var button: String?
    var showsEnd = false
    var top: CGFloat = 40
    @ObservationIgnored var level: () -> Double = { 0.1 }
    @ObservationIgnored var frame = CGRect.zero
}

struct EdgeWindowView: View {
    let model: EdgeModel
    var body: some View {
        EdgeCard(side: model.side, isOn: model.isOn, isError: model.isError, size: model.size, title: model.title, text: model.text, button: model.button, showsEnd: model.showsEnd, top: model.top, level: model.level, action: { Overlay.shared.pressButton() }, isOver: model.isOver, open: { Overlay.shared.open() }, onFrame: { model.frame = $0 })
            .id(model.side)
    }
}
