// A window with a file that can be dragged out of it. Run: DragBox some.m4a. Build: swiftc tests/DragBox.swift -o .build/DragBox
import AppKit
final class Tile: NSView, NSDraggingSource {
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
    override func draw(_ r: NSRect) { NSColor.systemTeal.setFill(); r.fill() }
    override func mouseDragged(with e: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: URL(filePath: CommandLine.arguments[1]) as NSURL)
        item.setDraggingFrame(.init(origin: convert(e.locationInWindow, from: nil), size: .init(width: 40, height: 40)), contents: NSImage(systemSymbolName: "waveform", accessibilityDescription: nil))
        beginDraggingSession(with: [item], event: e, source: self)
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: .init(x: 260, y: 310, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
window.title = "DragBox"
window.contentView = Tile()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
