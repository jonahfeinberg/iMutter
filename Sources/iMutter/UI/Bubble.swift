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

/// The bubble itself. It wobbles with the voice, swirls while thinking and turns red for errors.
final class BubbleView: NSView {
    private let body = NSView(), holder = NSView()
    private var shine: NSHostingView<Shine>!
    private var link: CADisplayLink?
    private var level = 0.0, shown = 0.0, shrink = 1.0, turn = 0.0, lastTime = 0.0
    private var made: (Choices.Bend, CGFloat)?
    private let read: () -> (state: Dictation.State, level: Double)
    private var state = Dictation.State.idle

    init(size: CGFloat = 40, read: @escaping () -> (state: Dictation.State, level: Double)) {
        self.read = read
        super.init(frame: .init(x: 0, y: 0, width: size * 1.8, height: size * 1.8))
        wantsLayer = true
        body.wantsLayer = true
        holder.wantsLayer = true
        shine = NSHostingView(rootView: Shine(state: .idle))
        shine.wantsLayer = true
        addSubview(body)
        body.addSubview(holder)
        body.addSubview(shine)
        resize(size)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var size: CGFloat = 40
    func resize(_ new: CGFloat) {
        size = new
        setFrameSize(.init(width: new * 1.8, height: new * 1.8))
        body.frame = .init(x: new * 0.4, y: new * 0.4, width: new, height: new)
        holder.frame = body.bounds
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
        link = displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    func setRunning(_ on: Bool) { link?.isPaused = !on }
    var isGone: Bool { shown < 0.02 }

    @objc private func step() {
        setGlass()
        let (state, loud) = read()
        if state != self.state { self.state = state; shine.rootView = Shine(state: state) }
        let now = CACurrentMediaTime(), dt = min(now - lastTime, 0.05), calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        lastTime = now
        level += ((state == .listening && !calm ? loud : 0.12) - level) * min(dt * 12, 1)
        shown += ((state == .idle ? 0 : 1) - shown) * min(dt * 11, 1)
        turn += calm ? 0 : dt * (0.6 + level * 2.2)
        // A stretch along a slowly turning line, like a soap bubble wobbling.
        let stretch = 0.02 + 0.15 * level * (0.75 + 0.25 * sin(now * 9)), h = size / 2, grow = (0.6 + 0.4 * shown) * (1 + 0.06 * level)
        var t = CATransform3DMakeTranslation(h, h, 0)
        t = CATransform3DRotate(t, turn, 0, 0, 1)
        t = CATransform3DScale(t, (1 + stretch) * grow, (1 - stretch) * grow, 1)
        t = CATransform3DRotate(t, -turn, 0, 0, 1)
        t = CATransform3DTranslate(t, -h, -h, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.layer?.transform = t
        holder.layer?.masksToBounds = false
        holder.layer?.transform = CATransform3DMakeScale(shrink, shrink, 1)
        shine.layer?.transform = CATransform3DMakeScale(size / 40, size / 40, 1)
        CATransaction.commit()
        body.alphaValue = shown
        body.isHidden = isGone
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
    func updateNSView(_ v: BubbleView, context: Context) { context.coordinator.state = state }
    func sizeThatFits(_ p: ProposedViewSize, nsView: BubbleView, context: Context) -> CGSize? { .init(width: size * 1.8, height: size * 1.8) }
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
        view = BubbleView { (Dictation.shared.state, Double(Dictation.shared.level)) }
        bubble.contentView = view
        bubble.ignoresMouseEvents = true
        glint.ignoresMouseEvents = true
        let host = NSHostingView(rootView: NoticeView(notice: nil))
        host.sizingOptions = []  // Otherwise it resizes its window.
        message.contentView = host
        Dictation.shared.onShimmer = { [weak self] rects in rects.forEach { self?.shine($0) } }
        watch()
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
        let size: CGFloat = switch c.size { case .small: 30; case .medium: 40; case .large: 56 }
        let screen = NSScreen.main ?? NSScreen.screens[0], area = screen.visibleFrame, side = size * 1.8, edge: CGFloat = 6
        if abs(view.frame.width - side) > 0.5 { view.resize(size); bubble.setContentSize(.init(width: side, height: side)) }
        var spot = switch c.corner {
        case .bottomRight, .typing: CGPoint(x: area.maxX - side - edge, y: area.minY + edge)
        case .bottomLeft: CGPoint(x: area.minX + edge, y: area.minY + edge)
        case .topRight: CGPoint(x: area.maxX - side - edge, y: area.maxY - side - edge)
        case .topLeft: CGPoint(x: area.minX + edge, y: area.maxY - side - edge)
        }
        if c.corner == .typing, d.isActive, let field = d.field, let caret = field.bounds(of: .init(location: 0, length: 1)) {
            spot = CGPoint(x: max(area.minX, caret.minX - side), y: min(max(area.minY, caret.midY - side / 2), area.maxY - side))
        }
        if d.state != .idle, c.showsBubble {
            if d.state == .listening || !bubble.isVisible { bubble.setFrameOrigin(spot) }
            view.setRunning(true)
            bubble.orderFrontRegardless()
        } else if bubble.isVisible {
            Task { try? await Task.sleep(for: .milliseconds(500)); if d.state == .idle || !Settings.shared.choices.showsBubble { bubble.orderOut(nil); view.setRunning(false) } }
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
