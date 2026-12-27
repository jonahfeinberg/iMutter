import AppKit
import SwiftUI

/// Apple's glass, using the look that bends what's behind it. That look isn't in Apple's public documentation,
/// so if a macOS update removes it, this falls back to the normal clear glass.
@MainActor
func bubbleGlass(_ size: CGFloat, look: Int) -> NSGlassEffectView {
    let g = NSGlassEffectView(frame: .init(x: 0, y: 0, width: size, height: size))
    g.style = .clear
    g.cornerRadius = size / 2
    g.contentView = NSView()
    let pick = NSSelectorFromString("set_variant:")
    if g.responds(to: pick) {
        typealias Call = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(g.method(for: pick), to: Call.self)(g, pick, look)
    }
    return g
}

/// Shine, swirl and error color, drawn on top of the glass. Designed at 40 points.
struct Shine: View {
    let state: Dictation.State
    var body: some View {
        ZStack {
            Circle().fill(.red.opacity(state == .error ? 0.5 : 0))
            if state == .thinking {
                TimelineView(.animation) { c in
                    let n = c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
                    ZStack { ForEach(0..<2) { i in
                        Circle().trim(from: 0, to: 0.3).stroke(AngularGradient(colors: [.clear, .white.opacity(0.9), Color(red: 0.35, green: 0.4, blue: 0.55).opacity(0.75)], center: .center, startAngle: .zero, endAngle: .degrees(108)), style: .init(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(Double(i) * 180 + n * 110))
                    } }.padding(9).blur(radius: 1.4)
                }
            }
            Circle().fill(RadialGradient(stops: [.init(color: .clear, location: 0.55), .init(color: Color(red: 0.2, green: 0.25, blue: 0.4).opacity(0.24), location: 1)], center: .init(x: 0.44, y: 0.4), startRadius: 0, endRadius: 24))
            Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5)
            Circle().inset(by: 0.5).strokeBorder(LinearGradient(colors: [.white, .white.opacity(0.12), .white.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            Ellipse().fill(.white.opacity(0.95)).frame(width: 9, height: 3.6).rotationEffect(.degrees(-34)).blur(radius: 0.5).offset(x: -7, y: -10.5)
            Circle().fill(.white.opacity(0.9)).frame(width: 2).offset(x: -13, y: -4)
        }
        .frame(width: 40, height: 40)
        .animation(.easeOut(duration: 0.25), value: state)
    }
}

/// The bubble itself. It swells up as if it's being blown, moves with the voice, swirls while thinking, turns red for
/// errors, and snaps shut when it's done. It's solid the whole time: only its shape moves.
final class BubbleView: NSView {
    /// The view is this much wider than the bubble, to leave room for wobbling and floating up.
    static let room: CGFloat = 2.6
    private let body = NSView(), holder = NSView()
    private var shine: NSHostingView<Shine>!
    private var link: CADisplayLink?
    private var level = 0.0, shrink = 1.0, turn = 0.0, lastTime = 0.0, clock = 0.0
    private var made: (Choices.Bend, CGFloat)?
    private let read: () -> (state: Dictation.State, level: Double)
    private var state = Dictation.State.idle

    /// Springs for size, height and wobble. Wobble makes it wide one moment and tall the next.
    private var scale = Spring(pull: 190, drag: 18), lift = Spring(pull: 150, drag: 19), wobble = Spring(pull: 820, drag: 10)
    private var hasFilled = false
    /// Seconds since it started closing, and how big it was then.
    private var closing: Double?
    private var closedFrom = 1.0
    /// 1 floats up from below, -1 drops from above.
    var from = 1.0
    /// Lets the person drag the bubble to another corner.
    var onDrop: ((CGPoint) -> Void)?

    init(size: CGFloat = 40, read: @escaping () -> (state: Dictation.State, level: Double)) {
        self.read = read
        super.init(frame: .init(x: 0, y: 0, width: size * Self.room, height: size * Self.room))
        wantsLayer = true
        layer?.masksToBounds = false
        body.wantsLayer = true
        holder.wantsLayer = true
        shine = NSHostingView(rootView: Shine(state: .idle))
        shine.wantsLayer = true
        addSubview(body)
        body.addSubview(holder)
        body.addSubview(shine)
        body.isHidden = true
        resize(size)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var size: CGFloat = 40
    func resize(_ new: CGFloat) {
        size = new
        setFrameSize(.init(width: new * Self.room, height: new * Self.room))
        body.layer?.transform = CATransform3DIdentity
        body.frame = .init(x: new * (Self.room - 1) / 2, y: new * (Self.room - 1) / 2, width: new, height: new)
        holder.layer?.transform = CATransform3DIdentity
        holder.frame = body.bounds
        shine.layer?.transform = CATransform3DIdentity
        shine.frame = .init(x: 0, y: 0, width: 40, height: 40)
        made = nil
    }

    private func setGlass() {
        let bend = Settings.shared.choices.bend
        guard made?.0 != bend || made?.1 != size else { return }
        made = (bend, size)
        // The glass is drawn large and shrunk, which keeps the bending soft at this small size.
        let big = bend == .gentle ? size : size * 2.4
        holder.subviews.forEach { $0.removeFromSuperview() }
        holder.addSubview(bubbleGlass(big, look: bend == .gentle ? 19 : 11))
        shrink = size / big
    }

    override func viewDidMoveToWindow() {
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func setRunning(_ on: Bool) { link?.isPaused = !on }

    // MARK: Dragging

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { onDrop != nil && super.hitTest(point) != nil ? self : nil }
    override func mouseDragged(with event: NSEvent) {
        guard onDrop != nil, let window else { return }
        window.setFrameOrigin(.init(x: window.frame.minX + event.deltaX, y: window.frame.minY - event.deltaY))
    }
    override func mouseUp(with event: NSEvent) { if let window { onDrop?(.init(x: window.frame.midX, y: window.frame.midY)) } }
    override func resetCursorRects() { if onDrop != nil { addCursorRect(body.frame, cursor: .openHand) } }

    // MARK: Movement

    private struct Spring {
        let pull: Double, drag: Double
        var at = 0.0, speed = 0.0
        init(pull: Double, drag: Double) { self.pull = pull; self.drag = drag }
        mutating func step(_ d: Double, to goal: Double) { speed += (pull * (goal - at) - drag * speed) * d; at += speed * d }
    }

    private static let swell = 0.08, snap = 0.14

    private func open() {
        // Coming back while it's still closing carries on from the size it has.
        if closing == nil { (scale.at, scale.speed) = (0, 1.5); (lift.at, lift.speed) = (-Double(size) * 0.42 * from, 0) }
        closing = nil
        hasFilled = false
        // Tall and narrow at first, like a drop being pulled off a wand.
        wobble.speed = -3.4
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = min(now - lastTime, 0.05)
        lastTime = now
        advance(dt)
    }

    /// Moves everything on by some seconds.
    func advance(_ dt: Double) {
        setGlass()
        let (state, loud) = read(), calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if state != self.state {
            if self.state == .idle { open() } else if state == .idle { closing = 0; closedFrom = scale.at } else { wobble.speed += 3 }
            self.state = state
            if state != .idle { shine.rootView = Shine(state: state) }
        }
        clock += dt
        level += ((state == .listening && !calm ? loud : 0.12) - level) * min(dt * 12, 1)
        turn += calm ? 0 : dt * (0.6 + level * 2.2)

        if let t = closing.map({ $0 + dt }) {
            closing = t
            // A quick breath out, then it snaps to nothing, faster and faster.
            let x = (t - Self.swell) / Self.snap
            scale.at = closedFrom * (x < 0 ? 1 + 0.09 * sin((1 + x * Self.snap / Self.swell) * .pi / 2) : 1.09 * max(0, 1 - x * x * x))
            scale.speed = 0
            // It squeezes tall as it goes.
            if x > 0 { wobble.speed -= 26 * dt }
            if t > Self.swell + Self.snap { closing = nil; scale.at = 0 }
        } else if state != .idle {
            // Small steps keep the springs steady even when a frame is late.
            for _ in 0..<6 {
                scale.step(dt / 6, to: 1)
                lift.step(dt / 6, to: 0)
                if !hasFilled, scale.at >= 1 { hasFilled = true; wobble.speed += 3.2 }
            }
        }
        for _ in 0..<6 { wobble.step(dt / 6, to: 0) }
        if calm {
            // Without motion, a plain fade is kinder.
            alphaValue += ((closing == nil && state != .idle ? 1 : 0) - alphaValue) * min(dt * 14, 1)
            (scale.at, lift.at, wobble.at) = (state == .idle && closing == nil ? 0 : 1, 0, 0)
        } else { alphaValue = 1 }

        // A stretch along a slowly turning line, like a soap bubble in a breeze, on top of the wobble.
        let h = size / 2, soft = (0.02 + 0.15 * level * (0.75 + 0.25 * sin(clock * 9))) * min(scale.at, 1), grow = max(scale.at, 0.001) * (1 + 0.06 * level)
        let wide = max(-0.2, min(0.2, wobble.at))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var t = CATransform3DMakeTranslation(h, h + lift.at, 0)
        t = CATransform3DScale(t, 1 + wide, 1 - wide, 1)
        t = CATransform3DRotate(t, turn, 0, 0, 1)
        t = CATransform3DScale(t, (1 + soft) * grow, (1 - soft) * grow, 1)
        t = CATransform3DRotate(t, -turn, 0, 0, 1)
        t = CATransform3DTranslate(t, -h, -h, 0)
        body.layer?.transform = t
        holder.layer?.masksToBounds = false
        holder.layer?.transform = CATransform3DMakeScale(shrink, shrink, 1)
        shine.layer?.transform = CATransform3DMakeScale(size / 40, size / 40, 1)
        body.isHidden = scale.at < 0.03
        CATransaction.commit()
    }
}

/// Shows the bubble inside a settings page or the setup guide.
struct BubblePreview: NSViewRepresentable {
    var state: Dictation.State, size: CGFloat = 56
    final class Holder { var state = Dictation.State.idle }
    func makeCoordinator() -> Holder { Holder() }
    func makeNSView(context: Context) -> BubbleView {
        let holder = context.coordinator
        holder.state = state
        return BubbleView(size: size) {
            let n = CACurrentMediaTime()
            return (holder.state, 0.5 + 0.35 * sin(n * 5.1) * sin(n * 2.3) + 0.15 * sin(n * 9.7))
        }
    }
    func updateNSView(_ v: BubbleView, context: Context) {
        context.coordinator.state = state
        if abs(v.frame.width - size * BubbleView.room) > 0.5 { v.resize(size) }
    }
    func sizeThatFits(_ p: ProposedViewSize, nsView: BubbleView, context: Context) -> CGSize? { .init(width: size * BubbleView.room, height: size * BubbleView.room) }
}

private struct NoticeView: View {
    let notice: Dictation.Notice?
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            if let notice {
                HStack(spacing: 12) {
                    Text(notice.text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    if let button = notice.button { Button(button) { Dictation.shared.pressNotice() }.buttonStyle(.glass).controlSize(.small) }
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
                .padding(12)
                .transition(.opacity)
            }
        }.animation(.easeOut(duration: 0.2), value: notice)
    }
}

/// A soft glint over words that were just changed.
private struct Glint: View {
    @State private var at = -0.6
    var body: some View {
        GeometryReader { g in
            RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [.clear, .cyan.opacity(0.35), .white.opacity(0.65), .purple.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(60, g.size.width * 0.6)).offset(x: at * (g.size.width + 60))
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .onAppear { withAnimation(.easeInOut(duration: 0.6)) { at = 1.1 } }
    }
}

/// Owns the small windows that float over everything: the bubble, messages and the glint.
@MainActor
final class Overlay {
    static let shared = Overlay()
    private let bubble = Overlay.panel(), message = Overlay.panel(), glint = Overlay.panel()
    private var view: BubbleView!

    static func panel() -> NSPanel {
        let p = NSPanel(contentRect: .init(x: 0, y: 0, width: 72, height: 72), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }

    var isOverMessage: Bool { message.isVisible && !message.ignoresMouseEvents && message.frame.contains(NSEvent.mouseLocation) }

    func begin() {
        view = BubbleView { [weak self] in
            let d = Dictation.shared
            if d.state == .idle, let self, self.isPreviewing, Settings.shared.choices.showsBubble {
                let n = CACurrentMediaTime()
                return (.listening, 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3) + 0.12 * sin(n * 9.7))
            }
            return (d.state, Double(d.level))
        }
        bubble.contentView = view
        bubble.ignoresMouseEvents = true
        glint.ignoresMouseEvents = true
        let host = NSHostingView(rootView: NoticeView(notice: nil))
        host.sizingOptions = []  // Otherwise it resizes its window.
        message.contentView = host
        Dictation.shared.onShimmer = { [weak self] rects in rects.forEach { self?.shine($0) } }
        watch()
    }

    /// Shows the real bubble while its settings are open, so it can be sized and dragged to a corner.
    var isPreviewing = false {
        didSet {
            guard isPreviewing != oldValue, view != nil else { return }
            bubble.ignoresMouseEvents = !isPreviewing
            view.onDrop = isPreviewing ? { [weak self] in self?.drop(at: $0) } : nil
            bubble.invalidateCursorRects(for: view)
            update()
        }
    }

    private func drop(at p: CGPoint) {
        guard let area = (bubble.screen ?? NSScreen.main)?.visibleFrame else { return }
        let right = p.x > area.midX, top = p.y > area.midY
        Settings.shared.choices.corner = top ? (right ? .topRight : .topLeft) : (right ? .bottomRight : .bottomLeft)
        update()
    }

    private func watch() {
        withObservationTracking {
            _ = Dictation.shared.state
            _ = Dictation.shared.notice
            _ = Settings.shared.choices
        } onChange: { Task { @MainActor in self.update(); self.watch() } }
        update()
    }

    private func update() {
        let c = Settings.shared.choices, d = Dictation.shared
        let size = CGFloat(min(max(c.bubbleSize, 24), 90)), full = size * BubbleView.room, side = size * 1.8 + 6
        let screen = NSScreen.main ?? NSScreen.screens[0], area = screen.visibleFrame, near = size * 0.9 + 6
        if abs(view.frame.width - full) > 0.5 { view.resize(size); bubble.setContentSize(.init(width: full, height: full)) }
        var spot = switch c.corner {
        case .bottomRight, .typing: CGPoint(x: area.maxX - near, y: area.minY + near)
        case .bottomLeft: CGPoint(x: area.minX + near, y: area.minY + near)
        case .topRight: CGPoint(x: area.maxX - near, y: area.maxY - near)
        case .topLeft: CGPoint(x: area.minX + near, y: area.maxY - near)
        }
        if c.corner == .typing, d.isActive, let field = d.field, let caret = field.bounds(of: .init(location: 0, length: 1)) {
            spot = CGPoint(x: max(area.minX + near, caret.minX - near), y: min(max(area.minY + near, caret.midY), area.maxY - near))
        }
        view.from = spot.y > area.midY ? -1 : 1
        let origin = CGPoint(x: spot.x - full / 2, y: spot.y - full / 2), previews = isPreviewing && d.state == .idle
        if d.state != .idle || previews, c.showsBubble {
            if bubble.isVisible, previews {
                NSAnimationContext.runAnimationGroup { $0.duration = 0.38; $0.timingFunction = .init(controlPoints: 0.2, 1.1, 0.3, 1); bubble.animator().setFrameOrigin(origin) }
            } else if d.state == .listening || !bubble.isVisible { bubble.setFrameOrigin(origin) }
            view.setRunning(true)
            bubble.orderFrontRegardless()
        } else if bubble.isVisible {
            // Time for the pop to finish.
            Task { try? await Task.sleep(for: .milliseconds(650)); if (d.state == .idle && !isPreviewing) || !Settings.shared.choices.showsBubble { bubble.orderOut(nil); view.setRunning(false) } }
        }
        (message.contentView as? NSHostingView<NoticeView>)?.rootView = NoticeView(notice: d.notice)
        message.ignoresMouseEvents = d.notice?.button == nil
        if d.notice != nil {
            let wide: CGFloat = 420, tall: CGFloat = 100, onLeft = [.bottomLeft, .topLeft].contains(c.corner), onTop = [.topRight, .topLeft].contains(c.corner)
            message.setFrame(.init(x: onLeft ? area.minX + side : area.maxX - wide - side + 10, y: onTop ? area.maxY - tall : area.minY + 6, width: wide, height: tall), display: true)
            message.orderFrontRegardless()
        } else { Task { try? await Task.sleep(for: .milliseconds(300)); if d.notice == nil { message.orderOut(nil) } } }
    }

    private func shine(_ rect: CGRect) {
        guard rect.width > 2, rect.width < 1600, rect.height < 400 else { return }
        glint.setFrame(rect.insetBy(dx: -4, dy: -2), display: false)
        let host = NSHostingView(rootView: Glint())
        host.sizingOptions = []
        glint.contentView = host
        glint.orderFrontRegardless()
        Task { try? await Task.sleep(for: .milliseconds(750)); glint.orderOut(nil) }
    }
}
