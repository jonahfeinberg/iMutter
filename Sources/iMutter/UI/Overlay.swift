import AppKit
import SwiftUI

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

/// macOS only lets the app in front change the pointer, unless it asks. The shape is there while another app is in front.
@MainActor
enum Pointer {
    private static let once: Void = {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let all = dlopen(nil, RTLD_NOW), let a = dlsym(all, "CGSMainConnectionID"), let b = dlsym(all, "CGSSetConnectionProperty") else { return }
        let me = unsafeBitCast(a, to: Connection.self)()
        _ = unsafeBitCast(b, to: SetProperty.self)(me, me, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()
    static func allow() { once }
}

/// Owns the small windows that float over everything: the black shape and the glint.
@MainActor
final class Overlay {
    static let shared = Overlay()
    private let panel = Overlay.panel(), glint = Overlay.panel()
    private let model = EdgeModel()
    private var hiding: Task<Void, Never>?, following: Task<Void, Never>?
    /// Room for the shape with as many words as it can have.
    static func room(_ size: CGFloat) -> CGSize { let zoom = EdgeCard.zoom(size); return .init(width: 90 + 240 * zoom, height: 60 + 270 * zoom + size) }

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

    /// The mouse is on the black part.
    var isOver: Bool { panel.isVisible && model.isOn && isMouseOver }
    /// A click there, counted from the top of the screen, was for the shape. Also right after it went away because of that click.
    func isAt(_ point: CGPoint) -> Bool { let f = place; return panel.isVisible && model.frame.contains(.init(x: point.x - f.minX, y: point.y - f.minY)) }
    private var isMouseOver: Bool {
        let p = NSEvent.mouseLocation, f = panel.frame
        return model.frame.contains(.init(x: p.x - f.minX, y: f.maxY - p.y))
    }

    /// For checks: where it is on the screen, with the top as zero.
    var place: CGRect { let f = panel.frame, top = NSScreen.screens[0].frame.maxY; return .init(x: f.minX, y: top - f.maxY, width: f.width, height: f.height) }
    var spot: CGPoint { .init(x: place.minX + model.frame.midX, y: place.minY + model.frame.minY + 18) }
    var isOut: Bool { panel.isVisible && model.isOn }
    var isOffering: Bool { offer != nil }
    var buttonSpot: CGPoint { .init(x: place.minX + model.frame.midX, y: place.minY + model.frame.maxY - 26 * EdgeCard.zoom(model.size)) }

    func begin() {
        model.level = { [weak self] in
            let d = Dictation.shared
            if d.state == .listening { return Double(d.level) }
            guard d.state == .idle, self?.isPreviewing == true else { return 0.12 }
            let n = CACurrentMediaTime()
            return 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3) + 0.12 * sin(n * 9.7)
        }
        let host = CatchView(rootView: EdgeWindowView(model: model))
        host.onOver = { [weak self] in self?.model.isOver = $0 }
        Drops.shared.onMove = { [weak self] in self?.dragged(to: $0, $1) }
        Drops.shared.onPass = { [weak self] in self?.passed() }
        Drops.shared.begin()
        host.sizingOptions = []  // Otherwise it resizes its window.
        host.safeAreaRegions = []
        panel.contentView = host
        panel.ignoresMouseEvents = true
        panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        glint.ignoresMouseEvents = true
        isReady = true
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification, NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Overlay.shared.cameOrWent() } }
        }
        Dictation.shared.onShimmer = { [weak self] rects in rects.forEach { self?.shine($0) } }
        watch()
    }
    private var isReady = false

    /// Shows the real one while its settings are open.
    var isPreviewing = false { didSet { if isPreviewing != oldValue, isReady { update() } } }
    /// Never over other apps. The window can still be open behind them.
    private var showsExample: Bool { isPreviewing && Windows.shared.isInFront }
    func cameOrWent() { if isPreviewing, isReady { update() } }

    /// A recording or video is being dragged, and the shape is out to catch it.
    private var isCatching = false { didSet { if isCatching != oldValue { update() } } }

    /// The video that's open in the browser, while the shape is out offering to transcribe it.
    private var offer: URL? { didSet { if offer != oldValue { update() } } }
    private var asking: Task<Void, Never>?, leftAt: Date?

    /// Pushing the mouse against the side, where the shape comes out, brings it out if there's a video open.
    private func passed() {
        guard isPushing else { asking?.cancel(); asking = nil; return }
        guard asking == nil else { return }
        asking = Task {
            // Not when the mouse only touches it on the way somewhere.
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, isPushing, offer == nil, !isCatching, !showsExample, Settings.shared.choices.showsBubble, NSEvent.pressedMouseButtons == 0, Dictation.shared.state == .idle, Dictation.shared.notice == nil, !SetupWindow.shared.isOpen || SetupWindow.shared.step == .catching,
                  let front = NSWorkspace.shared.frontmostApplication, Actions.isBrowser(front.bundleIdentifier ?? ""), let page = Tabs.address(front), Links.isVideo(page) else { return }
            leftAt = nil
            offer = page
        }
    }

    private var isPushing: Bool {
        let p = NSEvent.mouseLocation, f = frame(), full = Self.screen.frame, tall = Self.size * 0.62 + 80
        return switch Settings.shared.choices.side {
        case .right: p.x >= full.maxX - 2 && p.x <= full.maxX && p.y < f.maxY - 40 && p.y > f.maxY - 40 - tall
        case .left: p.x <= full.minX + 1 && p.x >= full.minX && p.y < f.maxY - 40 && p.y > f.maxY - 40 - tall
        case .top: p.y >= full.maxY - 2 && p.y <= full.maxY + 1 && abs(p.x - full.midX) < 100
        }
    }

    /// Goes back in once the mouse has been away for a moment.
    private func checkOffer() {
        guard offer != nil else { return }
        let p = NSEvent.mouseLocation, f = panel.frame
        if model.frame.insetBy(dx: -30, dy: -30).contains(.init(x: p.x - f.minX, y: f.maxY - p.y)) || isPushing { leftAt = nil; return }
        guard let leftAt else { leftAt = Date(); return }
        if Date().timeIntervalSince(leftAt) > 0.45 { offer = nil }
    }

    /// The button on the shape, for whatever it's showing.
    func pressButton() {
        guard let page = offer, Dictation.shared.notice == nil else { return Dictation.shared.pressNotice() }
        offer = nil
        Transcriber.shared.show(link: page.absoluteString)
    }

    private var wasFar = false

    private func dragged(to point: CGPoint?, _ what: URL?) {
        guard let point, Dictation.shared.state == .idle else { (isCatching, wasFar) = (false, false); return }
        // It comes out when the file gets close, and stays until it's clearly gone.
        // How far from the side it can be, and how far past the shape along it. Once the shape is out, it stays until the file is clearly gone.
        // People drag links around for other reasons, so those have to come closer.
        let isLink = what?.isFileURL == false, f = frame(), side = Settings.shared.choices.side
        let (out, along): (CGFloat, CGFloat) = isLink ? (isCatching ? (360, 80) : (side == .top ? 110 : 170, 0)) : isCatching ? (580, 200) : (470, 110)
        let area: CGRect = switch side {
        case .right: .init(x: f.maxX - out, y: f.minY - along, width: out + 100, height: f.height + 2 * along)
        case .left: .init(x: f.minX - 100, y: f.minY - along, width: out + 100, height: f.height + 2 * along)
        case .top: .init(x: f.minX - along, y: f.maxY - out, width: f.width + 2 * along, height: out + 100)
        }
        // The address bar is at the top too, so a link from there has to go down first. Higher than this, macOS opens Mission Control.
        if !area.contains(point) { wasFar = true }
        isCatching = area.contains(point) && (wasFar || !isLink || side != .top)
        if isCatching { offer = nil }
    }

    private func watch() {
        withObservationTracking {
            let d = Dictation.shared
            _ = (d.state, d.notice, d.caption, d.heading)
            _ = Settings.shared.choices
        } onChange: { Task { @MainActor in self.update(); self.watch() } }
        update()
    }

    private func update() {
        let c = Settings.shared.choices, d = Dictation.shared, catches = isCatching && d.state == .idle, offers = offer != nil && !catches && d.state == .idle && d.notice == nil, previews = showsExample && !catches && !offers && d.state == .idle && d.notice == nil
        // Messages still show with the bubble turned off, because some of them need an answer.
        let isOn = catches || offers || d.notice != nil || c.showsBubble && (d.state != .idle || previews)
        guard isOn else {
            model.isOn = false
            following?.cancel()
            setOver(false)
            hiding?.cancel()
            hiding = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { panel.orderOut(nil); (model.text, model.title, model.button, model.isError) = ("", "", nil, false) } }
            return
        }
        hiding?.cancel()
        // One size for the window, whatever the shape's is. Otherwise the shape falls behind the edge while it changes.
        let area = frame(), most = Self.room(90)
        panel.setFrame(.init(x: c.side == .left ? area.minX : c.side == .right ? area.maxX - most.width : area.midX - most.width / 2, y: area.maxY - most.height, width: most.width, height: most.height), display: true)
        panel.orderFrontRegardless()
        (model.side, model.size, model.top) = (c.side, Self.size, c.side == .top ? max(0, Self.screen.frame.maxY - Self.screen.visibleFrame.maxY) : 40)
        model.isError = d.state == .error
        if catches { (model.title, model.text, model.button, model.showsEnd) = ("", "Drop it to transcribe", nil, false) }
        else if let notice = d.notice { (model.title, model.text, model.button, model.showsEnd) = (notice.title, notice.text, notice.button, false) }
        else if offers { (model.title, model.text, model.button, model.showsEnd) = ("", "", "Transcribe this video", false) }
        else if previews { (model.title, model.text, model.button, model.showsEnd) = ("", "See you Thursday.", nil, true) }
        else { (model.title, model.text, model.button, model.showsEnd) = (d.heading, d.caption, nil, true) }
        if !model.isOn {
            // One frame closed first, so it grows from the edge.
            Task { try? await Task.sleep(for: .milliseconds(20)); if Dictation.shared.state != .idle || Dictation.shared.notice != nil || showsExample || isCatching || offer != nil { model.isOn = true } }
        }
        followMouse()
    }

    private static var screen: NSScreen { NSScreen.main ?? NSScreen.screens[0] }
    private static var size: CGFloat { CGFloat(min(max(Settings.shared.choices.bubbleSize, 24), 90)) }

    /// Where the window goes, on the side the person picked.
    private func frame() -> CGRect {
        let size = Self.size, room = Self.room(size), area = Self.screen.visibleFrame, full = Self.screen.frame, middle = full.midY + 40 + 10 + size * 0.31
        let origin: CGPoint = switch Settings.shared.choices.side {
        case .right: .init(x: area.maxX - room.width, y: middle - room.height)
        case .left: .init(x: area.minX, y: middle - room.height)
        case .top: .init(x: full.midX - room.width / 2, y: full.maxY - room.height)
        }
        return .init(origin: origin, size: room)
    }

    /// The window is bigger than the black part, and only the black part should take clicks.
    private func followMouse() {
        following?.cancel()
        following = Task {
            while !Task.isCancelled {
                setOver(isMouseOver)
                checkOffer()
                try? await Task.sleep(for: .milliseconds(model.isOver ? 30 : 60))
            }
        }
    }

    private func setOver(_ over: Bool) {
        // The whole window catches a file, so nobody has to aim.
        if isCatching { if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }; return }
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        if model.isOver != over { model.isOver = over; if !over { NSCursor.arrow.set() } }
        // The app underneath can change it back at any time.
        if over { Pointer.allow(); NSCursor.pointingHand.set() }
    }

    /// The black shape was clicked.
    func open() {
        if SetupWindow.shared.isOpen { return SetupWindow.shared.clickedShape() }
        // Someone who's talking keeps typing where they were, so the window only shows up.
        SettingsWindow.shared.show(quietly: Dictation.shared.isActive)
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
