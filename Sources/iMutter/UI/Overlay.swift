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

/// Owns the small windows that float over everything: the black shape and the glint.
@MainActor
final class Overlay {
    static let shared = Overlay()
    private let panel = Overlay.panel(), glint = Overlay.panel()
    private let model = EdgeModel()
    private var hiding: Task<Void, Never>?, following: Task<Void, Never>?
    /// Room for the shape at its biggest.
    private static let room = CGSize(width: 320, height: 330)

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

    var isOverMessage: Bool { panel.isVisible && model.isOn && model.button != nil && isMouseOver }
    private var isMouseOver: Bool {
        let p = NSEvent.mouseLocation, f = panel.frame
        return model.frame.contains(.init(x: p.x - f.minX, y: f.maxY - p.y))
    }

    func begin() {
        model.level = { [weak self] in
            let d = Dictation.shared
            if d.state == .listening { return Double(d.level) }
            guard d.state == .idle, self?.isPreviewing == true else { return 0.12 }
            let n = CACurrentMediaTime()
            return 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3) + 0.12 * sin(n * 9.7)
        }
        let host = NSHostingView(rootView: EdgeWindowView(model: model))
        host.sizingOptions = []  // Otherwise it resizes its window.
        host.safeAreaRegions = []
        panel.contentView = host
        panel.ignoresMouseEvents = true
        panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        glint.ignoresMouseEvents = true
        isReady = true
        Dictation.shared.onShimmer = { [weak self] rects in rects.forEach { self?.shine($0) } }
        watch()
    }
    private var isReady = false

    /// Shows the real one while its settings are open.
    var isPreviewing = false { didSet { if isPreviewing != oldValue, isReady { update() } } }

    private func watch() {
        withObservationTracking {
            let d = Dictation.shared
            _ = (d.state, d.notice, d.caption, d.heading)
            _ = Settings.shared.choices
        } onChange: { Task { @MainActor in self.update(); self.watch() } }
        update()
    }

    private func update() {
        let c = Settings.shared.choices, d = Dictation.shared, screen = NSScreen.main ?? NSScreen.screens[0], previews = isPreviewing && d.state == .idle && d.notice == nil
        // Messages still show with the bubble turned off, because some of them need an answer.
        let isOn = d.notice != nil || c.showsBubble && (d.state != .idle || previews)
        guard isOn else {
            model.isOn = false
            following?.cancel()
            panel.ignoresMouseEvents = true
            hiding?.cancel()
            hiding = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { panel.orderOut(nil); (model.text, model.title, model.button, model.isError) = ("", "", nil, false) } }
            return
        }
        hiding?.cancel()
        let size = CGFloat(min(max(c.bubbleSize, 24), 90)), room = CGSize(width: Self.room.width, height: Self.room.height + size), area = screen.visibleFrame, full = screen.frame
        let top = c.side == .top ? max(0, full.maxY - area.maxY) : 40, middle = full.midY + 40 + 10 + size * 0.31
        let origin: CGPoint = switch c.side {
        case .right: .init(x: area.maxX - room.width, y: middle - room.height)
        case .left: .init(x: area.minX, y: middle - room.height)
        case .top: .init(x: full.midX - room.width / 2, y: full.maxY - room.height)
        }
        panel.setFrame(.init(origin: origin, size: room), display: true)
        panel.orderFrontRegardless()
        (model.side, model.size, model.top) = (c.side, size, top)
        model.isError = d.state == .error
        if let notice = d.notice { (model.title, model.text, model.button, model.showsEnd) = (notice.title, notice.text, notice.button, false) }
        else if previews { (model.title, model.text, model.button, model.showsEnd) = ("", "See you Thursday.", nil, true) }
        else { (model.title, model.text, model.button, model.showsEnd) = (d.heading, d.caption, nil, true) }
        if !model.isOn {
            // One frame closed first, so it grows from the edge.
            Task { try? await Task.sleep(for: .milliseconds(20)); if Dictation.shared.state != .idle || Dictation.shared.notice != nil || isPreviewing { model.isOn = true } }
        }
        followMouse()
    }

    /// The window is bigger than the black part, and only the black part should take clicks.
    private func followMouse() {
        following?.cancel()
        guard model.button != nil else { panel.ignoresMouseEvents = true; return }
        following = Task {
            while !Task.isCancelled {
                let over = isMouseOver
                if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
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
