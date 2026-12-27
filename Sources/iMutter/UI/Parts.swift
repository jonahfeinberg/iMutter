import SwiftUI

/// Colors that follow light and dark.
private func pair(_ light: Int, _ dark: Int) -> Color {
    func color(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { color($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) })
}
let accent = pair(0x0A6CFF, 0x2474F2)
/// The accent, readable as text.
let accentText = pair(0x0059DB, 0x9CCBFF)
/// Icons and small buttons: blue on white, but near-white on dark, where blue is hard to read.
let mark = pair(0x0059DB, 0xEDF3FA)
let markFill = pair(0xE3EEFF, 0x353F4F)
let markFillHover = pair(0xD2E4FF, 0x434F62)
/// Outlines of things that can be clicked.
let edge = pair(0x8C9BAE, 0x8290A3)
let paper = pair(0xFFFFFF, 0x15181E)
let side = pair(0xF3F7FC, 0x1B1F27)
let card = pair(0xF4F7FB, 0x222833)
let field = pair(0xFFFFFF, 0x15181E)
let line = pair(0xDCE4EE, 0x3B4452)
let ink = pair(0x0C1B2E, 0xF1F5FA)
let faint = pair(0x4A5A70, 0xC3CEDC)

struct MainButton: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) private var isOn
    @State private var hovers = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 24).frame(height: 40).frame(maxWidth: wide ? .infinity : nil)
            .background(accent.mix(with: .white, by: hovers ? 0.12 : 0), in: .capsule)
            .opacity(isOn ? 1 : 0.4).scaleEffect(c.isPressed ? 0.97 : 1).contentShape(.capsule)
            .animation(.easeOut(duration: 0.15), value: c.isPressed).animation(.easeOut(duration: 0.15), value: hovers).onHover { hovers = $0 }
    }
}

struct QuietButton: ButtonStyle {
    var small = false
    @Environment(\.isEnabled) private var isOn
    @State private var hovers = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: small ? 13 : 14, weight: .medium)).foregroundStyle(mark)
            .padding(.horizontal, small ? 13 : 18).frame(height: small ? 28 : 38)
            .background(hovers ? markFillHover : markFill, in: .capsule)
            .opacity(isOn ? 1 : 0.4).scaleEffect(c.isPressed ? 0.97 : 1).contentShape(.capsule)
            .animation(.easeOut(duration: 0.15), value: hovers).onHover { hovers = $0 }
    }
}

struct PlainField: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).foregroundStyle(ink).padding(.horizontal, 11).padding(.vertical, 8).background(field, in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(edge.opacity(0.6)))
    }
}

/// A titled group of rows.
struct Card<Content: View>: View {
    var title = ""
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty { Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink).padding(.leading, 2) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Rectangle().fill(line).frame(height: 1).padding(.horizontal, 16) }
                        row
                    }
                }
            }.background(card, in: .rect(cornerRadius: 14))
        }
    }
}

/// One of a few big options.
struct Option: View {
    let title: String, about: String, isOn: Bool
    var icon = ""
    let pick: () -> Void
    @State private var hovers = false
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 13) {
                if !icon.isEmpty { Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(isOn ? mark : faint).frame(width: 24) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(ink)
                    if !about.isEmpty { Text(about).font(.system(size: 12.5)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).foregroundStyle(isOn ? accent : edge)
            }
            .padding(.horizontal, 15).padding(.vertical, 12)
            .background(isOn ? accent.opacity(0.13) : card, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? accent : hovers ? line : .clear, lineWidth: isOn ? 1.5 : 1)).contentShape(.rect)
        }.buttonStyle(.plain).onHover { hovers = $0 }.animation(.easeOut(duration: 0.18), value: isOn).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct Row<Control: View>: View {
    let title: String
    var about = ""
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(ink).fixedSize(horizontal: about.isEmpty, vertical: true)
                if !about.isEmpty { Text(about).font(.system(size: 12.5)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, 16).padding(.vertical, 11).frame(minHeight: 48)
        .accessibilityElement(children: .contain)
    }
}

struct Switch: View {
    let title: String
    var about = ""
    @Binding var on: Bool
    init(_ title: String, _ about: String = "", on: Binding<Bool>) { self.title = title; self.about = about; _on = on }
    var body: some View { Row(title: title, about: about) { Toggle(title, isOn: $on).labelsHidden().toggleStyle(.switch).tint(accent) } }
}

struct Pick<Value: Hashable>: View {
    let title: String
    var about = ""
    @Binding var value: Value
    let options: [(Value, String)]
    init(_ title: String, _ about: String, _ value: Binding<Value>, _ options: [(Value, String)]) { self.title = title; self.about = about; _value = value; self.options = options }
    init(_ title: String, _ value: Binding<Value>, _ options: [(Value, String)]) { self.init(title, "", value, options) }
    var body: some View {
        Row(title: title, about: about) { Picker(title, selection: $value) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize().tint(ink) }
    }
}

extension Pick where Value: CaseIterable & RawRepresentable, Value.RawValue == String {
    init(_ title: String, _ value: Binding<Value>) { self.init(title, "", value) }
    init(_ title: String, _ about: String, _ value: Binding<Value>) { self.init(title, about, value, Value.allCases.map { ($0, $0.rawValue) }) }
}

struct Keys: View {
    let keys: [String]
    var body: some View { HStack(spacing: 5) { ForEach(keys, id: \.self) { Text($0).fontWeight(.medium).padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(ink).background(field, in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(line)) } } }
}

struct DownloadStatus: View {
    let status: Downloads.Status
    let get: () -> Void
    var body: some View {
        switch status {
        case .missing: Button("Download", action: get)
        case .downloading(let f): HStack { ProgressView(value: min(max(f, 0), 1)).frame(width: 110); Text(f, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary) }
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .ready: Label { Text("Ready") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
        case .failed(let why): HStack { Text(why).foregroundStyle(.red).font(.system(size: 12)).lineLimit(2).frame(maxWidth: 170); Button("Retry", action: get) }
        }
    }
}

/// A clean window with no visible title bar.
@MainActor
func appWindow(_ title: String, size: CGSize, resizes: Bool = true, _ view: some View) -> NSWindow {
    var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
    if resizes { style.insert(.resizable) }
    let w = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
    w.title = title
    w.titlebarAppearsTransparent = true
    w.titleVisibility = .hidden
    w.isReleasedWhenClosed = false
    w.isMovableByWindowBackground = true
    w.backgroundColor = NSColor(paper)
    let host = NSHostingView(rootView: view.font(.system(size: 14)).foregroundStyle(ink).tint(accent).frame(maxWidth: .infinity, maxHeight: .infinity).background(paper).ignoresSafeArea())
    host.sizingOptions = []
    w.contentView = host
    w.setContentSize(size)
    w.appearance = Look.appearance
    w.center()
    Windows.shared.track(w)
    return w
}

@MainActor
enum Look {
    static var appearance: NSAppearance? { switch ProcessInfo.processInfo.environment["IMUTTER_DARK"] != nil ? .dark : Settings.shared.choices.look { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) } }
    static func update() { Windows.shared.all.forEach { $0.appearance = appearance } }
}

/// iMutter is only in the Dock while one of its windows is open.
@MainActor
final class Windows {
    static let shared = Windows()
    private(set) var all: [NSWindow] = []

    func track(_ window: NSWindow) {
        all.append(window)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated {
                self.all.removeAll { $0 === window }
                // Another window may be opening right now, so look again in a moment.
                Task { try? await Task.sleep(for: .milliseconds(250)); if self.all.isEmpty { NSApp.setActivationPolicy(.accessory) } }
            }
        }
    }

    func show(_ window: NSWindow) {
        if !all.contains(where: { $0 === window }) { track(window) }
        window.appearance = Look.appearance
        NSApp.setActivationPolicy(.regular)
        front(window)
    }

    /// macOS moves on to another app after a permission popup. This comes back.
    func front(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
