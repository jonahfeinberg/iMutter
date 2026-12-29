import AppKit
import SwiftUI

/// The menu bar icon and everything in its menu.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    static let shared = MenuBar()
    private var item: NSStatusItem!
    /// Runs when the menu opens. The setup guide uses it to see that the icon was found.
    var onOpen: (() -> Void)?
    private var choices: Choices { get { Settings.shared.choices } set { Settings.shared.choices = newValue } }

    func begin() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        watch()
        AudioDevices.onChange { [weak self] in self?.lookForMicrophones() }
        lookForMicrophones()
        // Makes everything once, so the first time isn't slower than the others.
        Task { try? await Task.sleep(for: .seconds(1)); let first = NSMenu(); menuNeedsUpdate(first); _ = first.size }
    }

    /// Asking the Mac for them can take a while, so the menu never waits for it.
    private var microphones: [AudioDevices.Input] = []
    private func lookForMicrophones() { Task { microphones = await Task.detached { AudioDevices.inputs() }.value } }

    private func watch() {
        withObservationTracking { _ = Dictation.shared.state } onChange: { Task { @MainActor in self.watch() } }
        let on = Dictation.shared.isActive
        item.button?.setAccessibilityLabel(on ? "iMutter, listening" : "iMutter")
        moving?.cancel()
        guard on else { item.button?.image = Self.icon(); return }
        // The bars move with the voice, like the big ones.
        moving = Task {
            var level = 0.0
            while !Task.isCancelled {
                let loud = Dictation.shared.state == .listening ? Double(Dictation.shared.level) : 0.1, now = CACurrentMediaTime()
                level += (loud - level) * (loud > level ? 0.6 : 0.3)
                var bars: [Double] = []
                for (i, most) in [0.62, 1, 0.84, 0.5].enumerated() {
                    let n = Double(i), wave: Double = sin(now * (7.3 + n * 1.7) + n * 1.9)
                    bars.append(min(level * 1.25, 1) * most * (0.62 + 0.38 * wave))
                }
                item.button?.image = Self.icon(bars)
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }
    private var moving: Task<Void, Never>?

    /// The black shape coming out of the side, with its four bars cut out. Each bar is as tall as its number, from 0 to 1.
    static func icon(_ bars: [Double] = [0.12, 0.52, 0.8, 0.5]) -> NSImage {
        let image = NSImage(size: .init(width: 18, height: 18), flipped: true) { _ in
            let shape = NSBezierPath()
            shape.move(to: .init(x: 18, y: 0))
            shape.curve(to: .init(x: 15, y: 2.5), controlPoint1: .init(x: 18, y: 2), controlPoint2: .init(x: 17, y: 2.5))
            shape.line(to: .init(x: 6.5, y: 2.5))
            shape.appendArc(withCenter: .init(x: 6.5, y: 9), radius: 6.5, startAngle: 270, endAngle: 90, clockwise: true)
            shape.line(to: .init(x: 15, y: 15.5))
            shape.curve(to: .init(x: 18, y: 18), controlPoint1: .init(x: 17, y: 15.5), controlPoint2: .init(x: 18, y: 16))
            shape.close()
            NSColor.black.setFill()
            shape.fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for (i, bar) in bars.prefix(4).enumerated() {
                let tall = 1.5 + 7 * min(max(bar, 0), 1)
                NSBezierPath(roundedRect: .init(x: 4 + CGFloat(i) * 3, y: 9 - tall / 2, width: 1.5, height: tall), xRadius: 0.75, yRadius: 0.75).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    func menuWillOpen(_ menu: NSMenu) { HotkeyCenter.shared.pause(true); onOpen?() }
    func menuDidClose(_ menu: NSMenu) { HotkeyCenter.shared.pause(false) }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let recent = History.shared.recent
        if !AX.isAllowed || !MicrophoneAccess.isAllowed { add(menu, "Finish setting up…", "exclamationmark.triangle") { SetupWindow.shared.show(onlyMissing: Settings.shared.choices.didSetup) }; menu.addItem(.separator()) }

        if let new = Updates.shared.found { add(menu, "Update to \(new.version)…", "arrow.down.circle") { Updates.shared.open() }; menu.addItem(.separator()) }

        let microphones = NSMenu()
        add(microphones, "Same as my Mac", "laptopcomputer", on: choices.microphone.isEmpty) { self.choices.microphone = "" }
        for m in self.microphones { add(microphones, m.name, Self.icon(m.name), on: choices.microphone == m.uid) { self.choices.microphone = m.uid } }
        sub(menu, "Microphone", "mic", microphones)
        let styles = NSMenu()
        for s in choices.styles { add(styles, s.name, s.name == "Texting" ? "message" : s.name == "Email" ? "envelope" : "doc.text", on: choices.otherStyle == s.name) { self.choices.otherStyle = s.name } }
        sub(menu, "Writing style", "pencil", styles)
        add(menu, "Literal mode", "quote.opening", on: choices.literal) { self.choices.literal.toggle() }
        menu.addItem(.separator())

        let list = NSMenu()
        for r in recent.prefix(10) { add(list, Self.short(r.text), "text.quote") { History.copy(r.text) } }
        if recent.isEmpty { list.addItem(NSMenuItem(title: "Nothing yet", action: nil, keyEquivalent: "")) }
        sub(menu, "Recent (click to copy)", "clock", list)
        if let last = recent.first {
            add(menu, "That was wrong…", "exclamationmark.bubble") { WrongWindow.shared.show(last) }
        }
        for t in Timers.shared.items.prefix(6) { add(menu, t.isReminder ? "\(t.title), \(When.write(t.date).lowercased())" : "\(t.title), \(Timers.left(t)) left (click to stop)", t.isReminder ? "bell" : "timer") { Timers.shared.remove(t.id) } }
        if Transcriber.shared.isWorking { add(menu, "Stop transcribing", "stop.circle") { Transcriber.shared.stop() } }
        add(menu, "Transcribe a file or link…", "waveform") { Transcriber.shared.open() }
        menu.addItem(.separator())

        add(menu, "Settings…", "gearshape", key: ",") { SettingsWindow.shared.show() }
        if Updates.shared.found == nil { add(menu, "Check for updates…", "arrow.down.circle") { Updates.shared.checkNow() } }
        add(menu, "Restart", "arrow.clockwise") { AppDelegate.restart() }
        add(menu, "Quit iMutter", "xmark.circle", key: "q") { NSApp.terminate(nil) }
    }

    private static func icon(_ microphone: String) -> String {
        let n = microphone.lowercased()
        if n.contains("airpod") { return "airpods" }
        if n.contains("iphone") { return "iphone" }
        if n.contains("macbook") || n.contains("built-in") { return "laptopcomputer" }
        return n.contains("headphone") || n.contains("headset") || n.contains("buds") || n.contains("beats") ? "headphones" : "mic"
    }

    private static func short(_ s: String) -> String { let line = s.replacingOccurrences(of: "\n", with: " "); return line.count > 52 ? line.prefix(50) + "…" : line }

    private func sub(_ menu: NSMenu, _ title: String, _ icon: String, _ inner: NSMenu) {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        i.preferredImageVisibility = .visible
        i.submenu = inner
        menu.addItem(i)
    }

    private func add(_ menu: NSMenu, _ title: String, _ icon: String = "", on: Bool = false, key: String = "", _ run: @escaping () -> Void) {
        let i = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: key)
        i.target = self
        i.state = on ? .on : .off
        i.representedObject = run
        // macOS 27 hides pictures in menus unless they ask to stay.
        i.preferredImageVisibility = .visible
        if !icon.isEmpty { i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        menu.addItem(i)
    }

    @objc private func pick(_ sender: NSMenuItem) { (sender.representedObject as? () -> Void)?() }
}

/// "That was wrong": the person says what it should have been, checks it, and it's saved to a file.
@MainActor
final class WrongWindow {
    static let shared = WrongWindow()
    private var window: NSWindow?
    func close() { window?.close() }
    func show(_ item: Dictated, wanted: String? = nil) {
        window?.close()
        window = appWindow("That was wrong", size: .init(width: 480, height: 470), WrongView(item: item, wanted: wanted ?? item.text) { [weak self] in self?.window?.close() })
        if let window { Windows.shared.show(window) }
    }
}

private struct WrongView: View {
    let item: Dictated
    @State var wanted: String
    let close: () -> Void
    @State private var changes: [KnownPhrase] = []
    /// The ones somebody ticked or unticked, by what was heard. The rest are only ticked if they sound alike.
    @State private var picked: [String: Bool] = [:]
    private func remembers(_ one: KnownPhrase) -> Bool { picked[one.heard] ?? Phrases.wasMisheard(one, raw: item.raw) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What should it have been?").font(brand(24))
            Text("iMutter heard: “\(item.raw)”").foregroundStyle(faint).lineLimit(4).textSelection(.enabled)
            TextEditor(text: $wanted).font(.system(size: 14)).scrollContentBackground(.hidden).padding(8).background(card, in: .rect(cornerRadius: 12))
            if !changes.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Remember from now on").font(.system(size: 13, weight: .semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(changes, id: \.heard) { one in
                                Toggle(isOn: .init(get: { remembers(one) }, set: { picked[one.heard] = $0 })) { Text("“\(one.heard)” is “\(one.meant)”").lineLimit(2) }.toggleStyle(.checkbox)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: min(CGFloat(changes.count) * 24, 84)).scrollBounceBehavior(.basedOnSize)
                }
            }
            Text("This is saved to a text file on your Mac, including what you said. Nothing is sent. If you’d like to help fix iMutter, remove anything private and email the file to jonah@jonahfeinberg.com.").font(.system(size: 12)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save and show file") { save(); NSWorkspace.shared.activateFileViewerSelecting([Paths.mistakes]) }
                Button("Save") { save() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
        }.padding(22).padding(.top, 14)
            .onChange(of: wanted, initial: true) { changes = Phrases.changes(from: item.text, to: wanted) }
    }
    private func save() {
        History.shared.report(item, wanted: wanted)
        let names = Dictation.fixes(from: item.text, to: wanted), kept = Phrases.changes(from: item.text, to: wanted).filter(remembers)
        for one in kept {
            // A name goes with the other names, so it also works when it sounds a little different.
            if names.contains(where: { $0.0.lowercased() == one.heard.lowercased() && $0.1 == one.meant }) {
                if let i = Settings.shared.choices.words.firstIndex(where: { $0.word == one.meant }) { if !Settings.shared.choices.words[i].heardAs.contains(one.heard) { Settings.shared.choices.words[i].heardAs.append(one.heard) } } else { Settings.shared.choices.words.append(KnownWord(word: one.meant, heardAs: [one.heard], learned: true)) }
            } else { Phrases.add(one, to: &Settings.shared.choices.phrases) }
        }
        if !kept.isEmpty { Dictation.shared.say(kept.count == 1 ? "Got it: “\(kept[0].meant)”" : "Got it. iMutter will remember those.") }
        close()
    }
}
