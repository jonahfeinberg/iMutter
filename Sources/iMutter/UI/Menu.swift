import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
    }

    private func watch() {
        withObservationTracking { _ = Dictation.shared.state } onChange: { Task { @MainActor in self.watch() } }
        let on = Dictation.shared.isActive
        let image = Bundle.main.url(forResource: on ? "menubar-listening" : "menubar", withExtension: "svg").flatMap { NSImage(contentsOf: $0) } ?? NSImage(systemSymbolName: "bubble", accessibilityDescription: nil)
        image?.size = .init(width: 18, height: 18)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.setAccessibilityLabel(on ? "iMutter, listening" : "iMutter")
    }

    func menuWillOpen(_ menu: NSMenu) { onOpen?() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let d = Dictation.shared, recent = History.shared.recent
        if !AX.isAllowed || !MicrophoneAccess.isAllowed { add(menu, "Finish setting up…", "exclamationmark.triangle") { SetupWindow.shared.show(onlyMissing: Settings.shared.choices.didSetup) }; menu.addItem(.separator()) }

        let microphones = NSMenu()
        add(microphones, "Same as my Mac", "laptopcomputer", on: choices.microphone.isEmpty) { self.choices.microphone = "" }
        for m in AudioDevices.inputs() { add(microphones, m.name, Self.icon(m.name), on: choices.microphone == m.uid) { self.choices.microphone = m.uid } }
        sub(menu, "Microphone", "mic", microphones)
        let styles = NSMenu()
        for s in choices.styles { add(styles, s.name, s.name == "Texting" ? "message" : s.name == "Email" ? "envelope" : "doc.text", on: choices.otherStyle == s.name) { self.choices.otherStyle = s.name } }
        sub(menu, "Writing style", "pencil", styles)
        add(menu, "Literal mode", "quote.opening", on: choices.literal) { self.choices.literal.toggle() }
        add(menu, "Wait until it’s sure", "text.badge.checkmark", on: choices.thinkOutLoud) { self.choices.thinkOutLoud.toggle() }
        menu.addItem(.separator())

        let list = NSMenu()
        for r in recent.prefix(10) { add(list, Self.short(r.text), "text.quote") { History.copy(r.text) } }
        if recent.isEmpty { list.addItem(NSMenuItem(title: "Nothing yet", action: nil, keyEquivalent: "")) }
        sub(menu, "Recent (click to copy)", "clock", list)
        if let last = recent.first {
            add(menu, "Copy raw version", "doc.on.doc") { History.copy(last.raw) }
            add(menu, "That was wrong…", "exclamationmark.bubble") { WrongWindow.shared.show(last) }
        }
        add(menu, "Transcribe a file…", "waveform") { FileWindow.shared.choose() }
        menu.addItem(.separator())

        if let until = d.pausedUntil, until > Date() { add(menu, "Resume now", "play") { d.pausedUntil = nil } } else { add(menu, "Pause for an hour", "pause") { d.pausedUntil = Date().addingTimeInterval(3600) } }
        add(menu, "Settings…", "gearshape", key: ",") { SettingsWindow.shared.show() }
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
        i.submenu = inner
        menu.addItem(i)
    }

    private func add(_ menu: NSMenu, _ title: String, _ icon: String = "", on: Bool = false, key: String = "", _ run: @escaping () -> Void) {
        let i = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: key)
        i.target = self
        i.state = on ? .on : .off
        i.representedObject = run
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
    func show(_ item: Dictated) {
        window?.close()
        window = appWindow("That was wrong", size: .init(width: 480, height: 400), WrongView(item: item, wanted: item.text) { [weak self] in self?.window?.close() })
        if let window { Windows.shared.show(window) }
    }
}

private struct WrongView: View {
    let item: Dictated
    @State var wanted: String
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What should it have been?").font(.system(size: 20, weight: .semibold))
            Text("iMutter heard: “\(item.raw)”").foregroundStyle(faint).lineLimit(4).textSelection(.enabled)
            TextEditor(text: $wanted).font(.system(size: 14)).scrollContentBackground(.hidden).padding(8).background(card, in: .rect(cornerRadius: 12))
            Text("This is saved to a text file on your Mac, including what you said. Nothing is sent. If you’d like to help fix iMutter, remove anything private and email the file to jonah@jonahfeinberg.com.").font(.system(size: 12)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save and show file") { save(); NSWorkspace.shared.activateFileViewerSelecting([Paths.mistakes]) }
                Button("Save") { save() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
        }.padding(22).padding(.top, 14)
    }
    private func save() {
        History.shared.report(item, wanted: wanted)
        for (heard, word) in Dictation.fixes(from: item.text, to: wanted) where Settings.shared.choices.learnsFromFixes && !Settings.shared.choices.words.contains(where: { $0.word == word }) {
            Settings.shared.choices.words.append(KnownWord(word: word, heardAs: [heard], learned: true))
        }
        close()
    }
}

/// Turns a sound or video file into text.
@MainActor
final class FileWindow {
    static let shared = FileWindow()
    @Observable final class Model { 
        var name = ""
        var text = ""
        var progress = 0.0
        var isDone = false
        var problem = ""
    }
    private var window: NSWindow?
    private var work: Task<Void, Never>?

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.message = "Choose a sound or video file. It stays on this Mac."
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { show(url) }
    }

    func show(_ url: URL) {
        work?.cancel()
        window?.close()
        let model = Model()
        model.name = url.lastPathComponent
        window = appWindow("Transcribe a file", size: .init(width: 560, height: 460), FileView(model: model))
        if let window { Windows.shared.show(window) }
        work = Task {
            do {
                try await SoundFile.transcribe(url) { text, progress in model.text = text; model.progress = progress }
                model.isDone = true
                if model.text.isEmpty { model.problem = "No speech found in this file." }
            } catch is CancellationError {} catch { model.problem = "Couldn’t read this file. \(error.localizedDescription)" }
        }
    }
}

private struct FileView: View {
    @Bindable var model: FileWindow.Model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.name).font(.system(size: 18, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            if !model.problem.isEmpty { Text(model.problem).foregroundStyle(.red) } else if !model.isDone { ProgressView(value: model.progress) }
            TextEditor(text: $model.text).font(.system(size: 14)).scrollContentBackground(.hidden).padding(8).background(card, in: .rect(cornerRadius: 12))
            HStack {
                Spacer()
                Button("Save…") { save() }
                Button("Copy") { History.copy(model.text) }.buttonStyle(MainButton())
            }.disabled(model.text.isEmpty)
        }.padding(22).padding(.top, 14)
    }
    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = (model.name as NSString).deletingPathExtension + ".txt"
        if panel.runModal() == .OK, let url = panel.url { try? model.text.write(to: url, atomically: true, encoding: .utf8) }
    }
}
