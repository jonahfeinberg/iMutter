// A window full of things to click by name. It says what got clicked. Build: swiftc tests/ClickBox.swift -o .build/ClickBox
import AppKit
setbuf(stdout, nil)
final class Hears: NSObject { @objc func hit(_ s: NSControl) { print("CLICKED", s.accessibilityLabel() ?? (s as? NSButton)?.title ?? "?") } }
/// Only listens to the mouse, like some web buttons.
final class Picture: NSView {
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "Fancy picture" }
    override func accessibilityPerformPress() -> Bool { false }
    override func isAccessibilitySelectorAllowed(_ s: Selector) -> Bool { s != #selector(accessibilityPerformPress) }
    override func draw(_ r: NSRect) { NSColor.systemTeal.setFill(); r.fill() }
    override func mouseDown(with e: NSEvent) { print("CLICKED Fancy picture (mouse)") }
}
let app = NSApplication.shared, hears = Hears()
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: .init(x: 200, y: 200, width: 560, height: 420), styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "ClickBox"
let names = ["Sign in", "Save", "Save as…", "Delete account", "Delete", "Settings & more", "Continue", "Subscribe now", "Résumé", "Add to cart", "Buy now"]
var views: [NSView] = names.map { NSButton(title: $0, target: hears, action: #selector(Hears.hit)) }
(views[6] as! NSButton).isEnabled = false
views.append(NSButton(checkboxWithTitle: "Dark mode", target: hears, action: #selector(Hears.hit)))
let icon = NSButton(image: NSImage(systemSymbolName: "gear", accessibilityDescription: nil)!, target: hears, action: #selector(Hears.hit)); icon.setAccessibilityLabel("Preferences"); views.append(icon)
let find = NSSearchField(string: "secret words"); find.placeholderString = "Search"; views.append(find)
let note = NSTextField(string: ""); note.placeholderString = "Your name"; views.append(note)
let picture = Picture(); picture.heightAnchor.constraint(equalToConstant: 40).isActive = true; picture.widthAnchor.constraint(equalToConstant: 120).isActive = true; views.append(picture)
let grid = NSGridView(views: stride(from: 0, to: views.count, by: 3).map { Array(views[$0..<min($0 + 3, views.count)]) }); grid.rowSpacing = 14; grid.columnSpacing = 14
let holder = NSView(); holder.addSubview(grid); grid.translatesAutoresizingMaskIntoConstraints = false
grid.topAnchor.constraint(equalTo: holder.topAnchor, constant: 20).isActive = true; grid.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 20).isActive = true
for v in [find, note] { v.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true }
window.contentView = holder
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
var focused = ""
Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
    let e = (window.firstResponder as? NSTextView)?.delegate as? NSTextField, now = e?.placeholderString ?? ""
    if now != focused { focused = now; if !now.isEmpty { print("CURSOR IN", now) } }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print("BOX", note.stringValue, "|", find.stringValue); exit(0) }
app.run()
