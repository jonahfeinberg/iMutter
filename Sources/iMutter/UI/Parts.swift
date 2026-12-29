import SwiftUI

/// Colors that follow light and dark.
private func pair(_ light: Int, _ dark: Int) -> Color {
    func color(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { color($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) })
}
/// The one color. For things that are on, or that just changed.
let accent = pair(0x2459F5, 0x4A78FF)
/// The accent, readable as text.
let accentText = pair(0x2459F5, 0x9DB7FF)
let ink = pair(0x000000, 0xF5F5F7)
let faint = pair(0x5A5A62, 0xB4B4BD)
/// Icons and small buttons.
let mark = ink
let markFill = pair(0xEBEBEE, 0x35353B)
let markFillHover = pair(0xDFDFE3, 0x43434A)
/// The groove and the pill of a row of choices.
let track = pair(0xE9E9EC, 0x111113)
let raised = pair(0xFFFFFF, 0x4A4A52)
/// Outlines of things that can be clicked.
let edge = pair(0x8A8A93, 0x85858F)
let paper = pair(0xFFFFFF, 0x1A1A1D)
let card = pair(0xF4F4F6, 0x26262A)
/// Groups of settings.
let panel = card
let field = pair(0xFFFFFF, 0x1A1A1D)
let line = pair(0xE3E3E6, 0x3A3A40)
/// Something went wrong.
let warn = pair(0xC4251B, 0xFF9A90)
/// Pictures of the app in use: what's behind them, what's on them, and the paper in them.
let scene = pair(0xF1F1F3, 0x29292D)
let deep = pair(0x000000, 0xF5F5F7)
let leaf = pair(0xFFFFFF, 0x3D3D44)

/// The same letters as the website.
func brand(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
    guard hasBrand else { return .system(size: size, weight: weight) }
    return .custom("FunnelDisplay-Light_" + (weight == .bold ? "Bold" : weight == .semibold ? "SemiBold" : weight == .medium ? "Medium" : "Regular"), size: size)
}
private let hasBrand: Bool = Bundle.main.url(forResource: "funnel-display", withExtension: "woff2").map { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) } ?? false

struct MainButton: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) private var isOn
    @State private var hovers = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(brand(15.5, .semibold)).foregroundStyle(paper)
            .padding(.horizontal, 24).frame(height: 40).frame(maxWidth: wide ? .infinity : nil)
            .background(ink.opacity(hovers ? 0.82 : 1), in: .capsule)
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
            if !title.isEmpty { Text(title).font(brand(16, .semibold)).foregroundStyle(ink).padding(.leading, 2).findable(title) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Rectangle().fill(line).frame(height: 1).padding(.horizontal, 16) }
                        row
                    }
                }
            }.background(panel, in: .rect(cornerRadius: 15))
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
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).foregroundStyle(isOn ? ink : edge)
            }
            .padding(.horizontal, 15).padding(.vertical, 12)
            .background(isOn ? paper : card, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? ink : hovers ? line : .clear, lineWidth: isOn ? 1.5 : 1)).contentShape(.rect)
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
        .findable(title)
        .accessibilityElement(children: .contain)
    }
}

struct Switch: View {
    let title: String
    var about = ""
    @Binding var on: Bool
    init(_ title: String, _ about: String = "", on: Binding<Bool>) { self.title = title; self.about = about; _on = on }
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovers = false
    var body: some View {
        Row(title: title, about: about) { Toggle(title, isOn: $on).labelsHidden().toggleStyle(.switch).tint(accent) }
            .background(hovers && isEnabled ? ink.opacity(0.035) : .clear, in: .rect(cornerRadius: 14)).contentShape(.rect)
            // The whole row works, not just the little switch.
            .onTapGesture { if isEnabled { withAnimation(.easeOut(duration: 0.18)) { on.toggle() } } }.onHover { hovers = $0 }.animation(.easeOut(duration: 0.12), value: hovers)
    }
}

/// A row of choices with a pill that slides to the one you pick.
struct Segments<Value: Hashable>: View {
    let title: String
    @Binding var value: Value
    let options: [(Value, String)]
    var icons: [String] = []
    var fills = true
    @Namespace private var space
    @State private var hovered: Value?
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (option, name) = options[i], isOn = option == value
                Button { withAnimation(.spring(duration: 0.34, bounce: 0.18)) { value = option } } label: {
                    HStack(spacing: 6) {
                        if icons.indices.contains(i) { Image(systemName: icons[i]).font(.system(size: 12.5, weight: .medium)) }
                        Text(name).lineLimit(1).fixedSize()
                    }
                    .font(.system(size: 13.5, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? mark : hovered == option ? ink : faint)
                    .padding(.horizontal, options.count > 3 ? 5 : 12).frame(maxWidth: fills ? .infinity : nil).frame(height: fills ? 34 : 28)
                    .background { if isOn { Capsule().fill(raised).shadow(color: .black.opacity(0.14), radius: 4, y: 1.5).matchedGeometryEffect(id: "pill", in: space) } }
                    .contentShape(.capsule)
                }.buttonStyle(.plain).onHover { hovered = $0 ? option : hovered == option ? nil : hovered }.accessibilityLabel("\(title): \(name)").accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }.padding(3).background(track, in: .capsule)
    }
}

/// A setting with a few choices, all in view. Only really long lists use a menu.
struct Pick<Value: Hashable>: View {
    let title: String
    var about = ""
    @Binding var value: Value
    let options: [(Value, String)]
    var isLong = false
    init(_ title: String, _ about: String, _ value: Binding<Value>, _ options: [(Value, String)], isLong: Bool = false) { self.title = title; self.about = about; _value = value; self.options = options; self.isLong = isLong }
    init(_ title: String, _ value: Binding<Value>, _ options: [(Value, String)]) { self.init(title, "", value, options) }
    var body: some View {
        if isLong, options.count <= 5 {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).foregroundStyle(ink)
                VStack(spacing: 2) { ForEach(options, id: \.0) { option, name in line(option, name) } }.padding(3).background(track, in: .rect(cornerRadius: 14))
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).findable(title)
        } else if isLong { Row(title: title, about: about) { Picker(title, selection: $value) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize().tint(ink) } } else if options.map(\.1.count).reduce(0, +) + options.count * 3 <= 27 {
            Row(title: title, about: about) { Segments(title: title, value: $value, options: options, fills: false).fixedSize() }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) { Text(title).foregroundStyle(ink); if !about.isEmpty { Text(about).font(.system(size: 12.5)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true) } }
                Segments(title: title, value: $value, options: options)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).findable(title)
        }
    }
    /// Long names get a line each.
    private func line(_ option: Value, _ name: String) -> some View {
        let isOn = option == value
        return Button { withAnimation(.easeOut(duration: 0.15)) { value = option } } label: {
            HStack {
                Text(name).font(.system(size: 13.5, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? mark : faint).lineLimit(1)
                Spacer()
                if isOn { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(mark) }
            }.padding(.horizontal, 12).frame(height: 32).background { if isOn { RoundedRectangle(cornerRadius: 11).fill(raised).shadow(color: .black.opacity(0.14), radius: 4, y: 1.5) } }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel("\(title): \(name)").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension Pick where Value: CaseIterable & RawRepresentable, Value.RawValue == String {
    init(_ title: String, _ value: Binding<Value>) { self.init(title, "", value) }
    init(_ title: String, _ about: String, _ value: Binding<Value>) { self.init(title, about, value, Value.allCases.map { ($0, $0.rawValue) }) }
}

/// Shows a shortcut. Click it, then press new keys to change it.
struct KeyPicker: View {
    let title: String
    @Binding var keys: Shortcut
    /// Keys something else already uses.
    var taken: Shortcut?
    @State private var listens = false
    @State private var problem = ""
    @State private var glows = false
    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Button { listens ? stop() : listen() } label: {
                HStack(spacing: 5) {
                    if listens { Text("Press new keys…").foregroundStyle(mark).fontWeight(.medium).padding(.vertical, 4).opacity(glows ? 1 : 0.55) } else { Keys(keys: keys.labels); Image(systemName: "pencil").font(.system(size: 12, weight: .semibold)).foregroundStyle(faint).padding(.leading, 3) }
                }.padding(.horizontal, 9).padding(.vertical, 4).background(listens ? markFill : .clear, in: .rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(listens ? accent : .clear, lineWidth: 1.5)).contentShape(.rect)
            }.buttonStyle(.plain).padding(.trailing, -9).fixedSize().accessibilityLabel("\(title) keys: \(keys.words). Change")
            if !problem.isEmpty { Text(problem).font(.system(size: 12)).foregroundStyle(warn).multilineTextAlignment(.trailing).frame(maxWidth: 210, alignment: .trailing).fixedSize(horizontal: false, vertical: true) }
        }.onDisappear(perform: stop)
    }
    private func listen() {
        problem = ""
        listens = true
        withAnimation(.easeInOut(duration: 0.6).repeatForever()) { glows = true }
        HotkeyCenter.shared.record { new in
            if new.key == 53 { stop(); return }
            if new == taken { problem = "You already use that one."; return }
            if let why = new.problem { problem = why; return }
            withAnimation(.spring(duration: 0.3)) { keys = new; problem = "" }
            stop()
        }
    }
    private func stop() { if listens { HotkeyCenter.shared.stopRecording() }; listens = false; glows = false }
}

struct KeysCard: View {
    @Binding var c: Choices
    @State private var globeIsBusy = GlobeKey.isBusy
    var title = ""
    /// Leaves out the explanations, for narrow places.
    var isShort = false
    var body: some View {
        Card(title: title) {
            Row(title: "Talk", about: isShort ? "" : "Hold, or tap twice for hands-free. Fn by itself works too.") { KeyPicker(title: "Talk", keys: $c.talkKey, taken: c.usesLiteralKey ? c.literalKey : nil) }
            Row(title: "Literal", about: isShort ? "" : "Types exactly what you say. Optional.") {
                HStack(spacing: 14) {
                    if c.usesLiteralKey { KeyPicker(title: "Literal", keys: $c.literalKey, taken: c.talkKey) }
                    Toggle("Use literal keys", isOn: $c.usesLiteralKey).labelsHidden().toggleStyle(.switch).tint(accent).disabled(!c.usesLiteralKey && c.literalKey == c.talkKey)
                }
            }
            if globeIsBusy, c.talkKey.isFnAlone || (c.usesLiteralKey && c.literalKey.isFnAlone) {
                Row(title: "Your Mac uses Fn too", about: "In Keyboard settings, set “Press 🌐 key to” to “Do Nothing”.") { Button("Open") { GlobeKey.openSettings() } }
            }
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in CFPreferencesAppSynchronize("com.apple.HIToolbox" as CFString); globeIsBusy = GlobeKey.isBusy }
    }
}

struct Keys: View {
    let keys: [String]
    var body: some View { HStack(spacing: 5) { ForEach(keys, id: \.self) { Text($0).fontWeight(.medium).padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(ink).background(field, in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(line)) } } }
}

struct DownloadStatus: View {
    let status: Downloads.Status
    let get: () -> Void
    let cancel: () -> Void
    var remove: (() -> Void)?
    var body: some View {
        switch status {
        case .missing: Button("Download", action: get)
        case .downloading(let f): HStack { ProgressView(value: min(max(f, 0), 1)).frame(width: 72); Text(f, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing); Button("Cancel", action: cancel).fixedSize().accessibilityLabel("Cancel download") }
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .ready: HStack(spacing: 12) { Label { Text("Ready") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }; if let remove { Button("Remove", action: remove) } }
        case .failed(let why): HStack { Text(why).foregroundStyle(warn).font(.system(size: 12)).lineLimit(2).frame(maxWidth: 170); Button("Retry", action: get) }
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
    /// For checks: puts windows behind everything, so they aren't in anyone's way.
    var isHidden = false
    /// iMutter is the app in front. Checks can pretend, since theirs stays in the back.
    var isInFront: Bool { (pretendsFront ?? NSApp.isActive) && !NSApp.isHidden }
    var pretendsFront: Bool? { didSet { Overlay.shared.cameOrWent() } }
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

    /// Quietly means the app in front keeps the keyboard.
    func show(_ window: NSWindow, quietly: Bool = false) {
        if !all.contains(where: { $0 === window }) { track(window) }
        window.appearance = Look.appearance
        if isHidden { window.orderBack(nil); return }
        NSApp.setActivationPolicy(.regular)
        if quietly { window.orderFrontRegardless() } else { front(window) }
    }

    /// macOS moves on to another app after a permission popup. This comes back.
    func front(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
