import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Notices a sound, video or link being dragged anywhere on the Mac, so the black shape can come out and catch it.
@MainActor
final class Drops {
    static let shared = Drops()
    /// Called with where the mouse is while something's being dragged, and with nil when it's let go.
    var onMove: (CGPoint?, URL?) -> Void = { _, _ in }
    /// Called while the mouse moves with nothing held down.
    var onPass: () -> Void = {}
    private var watchers: [Any] = [], seen = NSPasteboard(name: .drag).changeCount, dragged: URL?

    var isWatching: Bool { !watchers.isEmpty }

    func begin() {
        watch()
        // Watching takes the mouse's moves away from iMutter's own menus, and then their lines don't turn blue. So not while one is open.
        for (name, isOpen) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in MainActor.assumeIsolated { if isOpen { Drops.shared.rest() } else { Drops.shared.watch() } } }
        }
    }

    private func rest() { watchers.forEach(NSEvent.removeMonitor); watchers = [] }

    private func watch() {
        guard watchers.isEmpty else { return }
        if let w = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { _ in MainActor.assumeIsolated { Drops.shared.onPass() } }) { watchers.append(w) }
        // What's being dragged is looked at once per drag.
        if let w = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { _ in MainActor.assumeIsolated { Drops.shared.moved() } }) { watchers.append(w) }
        if let w = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { _ in MainActor.assumeIsolated { Drops.shared.ended() } }) { watchers.append(w) }
    }

    private func moved() {
        let board = NSPasteboard(name: .drag)
        if board.changeCount != seen { seen = board.changeCount; dragged = Self.find(on: board) }
        if let dragged { onMove(NSEvent.mouseLocation, dragged) }
    }

    private func ended() {
        guard dragged != nil else { return }
        dragged = nil
        // The drop itself comes a moment after the button.
        Task { try? await Task.sleep(for: .milliseconds(250)); if dragged == nil { onMove(nil, nil) } }
    }

    /// The file or link on it, if iMutter can do something with it.
    static func find(on board: NSPasteboard) -> URL? {
        if let file = file(on: board) { return file }
        // Files that aren't sounds or videos have an address too, and it isn't on the internet.
        guard let link = board.readObjects(forClasses: [NSURL.self])?.first as? URL, ["http", "https"].contains(link.scheme?.lowercased()), link.host() != nil else { return nil }
        return link
    }

    private static func file(on board: NSPasteboard) -> URL? {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.audiovisualContent.identifier]])?.first as? URL
    }
}

/// The black shape's view, which can also be dropped on.
final class CatchView: NSHostingView<EdgeWindowView> {
    var onOver: (Bool) -> Void = { _ in }
    required init(rootView: EdgeWindowView) { super.init(rootView: rootView); registerForDraggedTypes([.fileURL, .URL]) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard Drops.find(on: sender.draggingPasteboard) != nil else { return [] }
        onOver(true)
        return Self.takes(sender)
    }
    /// Some apps only let their links be linked to.
    private static func takes(_ drag: NSDraggingInfo) -> NSDragOperation { let allowed = drag.draggingSourceOperationMask; return allowed.contains(.copy) ? .copy : allowed.contains(.link) ? .link : allowed.intersection(.generic) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { Drops.find(on: sender.draggingPasteboard) == nil ? [] : Self.takes(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { onOver(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onOver(false)
        guard let found = Drops.find(on: sender.draggingPasteboard) else { return false }
        Task { if found.isFileURL { Transcriber.shared.show(found) } else { Transcriber.shared.show(link: found.absoluteString) } }
        return true
    }
}
