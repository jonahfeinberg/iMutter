import SwiftUI

let accent = Color(red: 0.36, green: 0.27, blue: 0.96)

/// The accent, light enough to read as text on a dark window.
let accentText = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(red: 0.66, green: 0.6, blue: 1, alpha: 1) : NSColor(red: 0.36, green: 0.27, blue: 0.96, alpha: 1) })

struct Behind: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// A titled group of rows on one glassy card.
struct Card<Content: View>: View {
    var title = ""
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !title.isEmpty { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Divider().opacity(0.6) }
                        row
                    }
                }
            }
            .background(.background.opacity(0.42), in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.08)))
        }
    }
}

struct Row<Control: View>: View {
    let title: String
    var about = ""
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !about.isEmpty { Text(about).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, 15).padding(.vertical, 9).frame(minHeight: 44)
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
        Row(title: title, about: about) { Picker(title, selection: $value) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize() }
    }
}

extension Pick where Value: CaseIterable & RawRepresentable, Value.RawValue == String {
    init(_ title: String, _ value: Binding<Value>) { self.init(title, "", value) }
    init(_ title: String, _ about: String, _ value: Binding<Value>) { self.init(title, about, value, Value.allCases.map { ($0, $0.rawValue) }) }
}

struct Keys: View {
    let keys: [String]
    var body: some View { HStack(spacing: 5) { ForEach(keys, id: \.self) { Text($0).fontWeight(.medium).padding(.horizontal, 9).padding(.vertical, 4).background(.primary.opacity(0.08), in: .rect(cornerRadius: 8)) } } }
}

struct DownloadStatus: View {
    let status: Downloads.Status
    let get: () -> Void
    var body: some View {
        switch status {
        case .missing: Button("Download", action: get)
        case .downloading(let f): HStack { ProgressView(value: min(max(f, 0), 1)).frame(width: 110); Text(f, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary) }
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .ready: Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let why): HStack { Text(why).foregroundStyle(.red).font(.system(size: 12)).lineLimit(2).frame(maxWidth: 170); Button("Retry", action: get) }
        }
    }
}

/// A window with a see-through background and no visible title bar.
@MainActor
func glassWindow(_ title: String, size: CGSize, _ view: some View) -> NSWindow {
    let w = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    w.title = title
    w.titlebarAppearsTransparent = true
    w.titleVisibility = .hidden
    w.isReleasedWhenClosed = false
    w.isMovableByWindowBackground = true
    w.isOpaque = false
    w.backgroundColor = .clear
    w.contentView = NSHostingView(rootView: view.font(.system(size: 13.5)).background(Behind()).ignoresSafeArea())
    w.setContentSize(size)
    w.center()
    return w
}
