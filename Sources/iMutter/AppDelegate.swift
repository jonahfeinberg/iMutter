import AppKit
import IOKit.ps

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var timer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = Self.editMenu()
        if Mover.offer() { return }
        // For trying what an update looks like, as often as you want. Nothing that changes is kept.
        if CommandLine.arguments.contains("--try-update") { let real = Settings.shared.choices; SetupWindow.shared.onTourEnd = { Settings.shared.saves = true; Settings.shared.choices = real; Settings.shared.choices.seenVersion = Updates.version; NSApp.terminate(nil) }; Settings.shared.saves = false; Settings.shared.choices.didSetup = true; Settings.shared.choices.seenVersion = ""; Settings.shared.historyNote = "a month now, instead of a day" }
        Hush.recover()
        Music.begin()
        Overlay.shared.begin()
        MenuBar.shared.begin()
        HotkeyCenter.shared.begin()
        Timers.shared.begin()
        if !Settings.shared.choices.didSetup { SetupWindow.shared.show() } else if SetupWindow.shared.showNews() {} else if !AX.isAllowed || !MicrophoneAccess.isAllowed { SetupWindow.shared.show(onlyMissing: true) }
        if SpeechEngine.isDownloaded { Task { try? await SpeechEngine.shared.load() } }
        Updates.shared.checkAtLaunch()
        Task { await Downloads.shared.findModels() }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in MainActor.assumeIsolated { Self.saveMemory(); Updates.shared.checkDaily() } }
    }

    func applicationWillTerminate(_ note: Notification) { Hush.end(); Downloads.shared.forgetRest() }

    /// Frees the big model when it hasn't been used, or when the battery is low.
    private static func saveMemory() {
        let c = Settings.shared.choices
        guard !Dictation.shared.isActive else { return }
        let low = c.unloadsOnLowBattery && batteryIsLow
        guard low || c.unloadMinutes > 0 else { return }
        Task { await LanguageModel.shared.unload(ifIdleFor: low ? 30 : Double(c.unloadMinutes) * 60) }
    }

    private static var batteryIsLow: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSBatteryPowerValue,
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return list.contains { ((IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any])?[kIOPSCurrentCapacityKey] as? Int ?? 100) <= 20 }
    }

    /// `imutter://start`, `stop` and `toggle`, for the Shortcuts app. Off unless turned on, because web pages can open links too.
    func application(_ app: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL { Transcriber.shared.show(url); continue }
            let d = Dictation.shared
            guard Settings.shared.choices.allowsShortcuts else { d.say("Turn on “Let Shortcuts start iMutter” in Settings first."); continue }
            switch url.host() {
            case "start": d.start(); d.goHandsFree()
            case "stop": d.stop()
            case "toggle": if d.state == .listening { d.stop() } else { d.start(); d.goHandsFree() }
            default: break
            }
        }
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { if !hasVisibleWindows || SetupWindow.shared.isTeachingSettings { SettingsWindow.shared.show() }; return true }

    @objc func openSettings() { SettingsWindow.shared.show() }

    static func restart() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in DispatchQueue.main.async { NSApp.terminate(nil) } }
    }

    /// Shown while one of iMutter's windows is open. Copy and paste need these too.
    private static func editMenu() -> NSMenu {
        let main = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit"), first = NSMenuItem(), app = NSMenu()
        let settings = app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        app.addItem(.separator())
        app.addItem(withTitle: "Hide iMutter", action: #selector(NSApplication.hide), keyEquivalent: "h")
        app.addItem(withTitle: "Quit iMutter", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        first.submenu = app
        main.addItem(first)
        for (title, action, key) in [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a"), ("Close", #selector(NSWindow.performClose), "w")] { edit.addItem(withTitle: title, action: action, keyEquivalent: key) }
        item.submenu = edit
        main.addItem(item)
        return main
    }
}
