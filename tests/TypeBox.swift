// A plain text window to test typing in. Build: swiftc tests/TypeBox.swift -o .build/TypeBox
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: .init(x: 200, y: 200, width: 520, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "TypeBox"
let scroll = NSTextView.scrollableTextView(), text = scroll.documentView as! NSTextView
text.font = .systemFont(ofSize: 15)
text.string = "Hi! "
window.contentView = scroll
window.makeKeyAndOrderFront(nil)
window.makeFirstResponder(text)
text.setSelectedRange(.init(location: 4, length: 0))
app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 25) { exit(0) }
app.run()
