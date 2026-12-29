import AppKit
import AVFoundation
import ServiceManagement

enum MicrophoneAccess {
    /// A yes stays a yes: macOS closes the app when that changes. Asking takes a moment, and the menu does it every time.
    static var isAllowed: Bool { if wasAllowed { return true }; wasAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized; return wasAllowed }
    nonisolated(unsafe) private static var wasAllowed = false
    static var isDenied: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)) }
    /// Shows the macOS popup, or opens System Settings if it was turned down before.
    static func request() async {
        if isDenied { openSettings("Privacy_Microphone") } else { _ = await AVCaptureDevice.requestAccess(for: .audio) }
    }
    static func openSettings(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
}

/// What macOS itself does when Fn is tapped, like opening the emoji picker.
enum GlobeKey {
    static var isBusy: Bool { (CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, "com.apple.HIToolbox" as CFString) as? Int ?? 2) != 0 }
    static func openSettings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }
}

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) { try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
}

/// Connects the keys to dictation, and keeps trying until Accessibility is allowed.
@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    private let hotkey = Hotkey()
    private var timer: Timer?
    var isRunning: Bool { hotkey.isRunning }

    func begin() {
        let d = Dictation.shared
        hotkey.onStart = { d.start(literal: $0) }
        hotkey.onStop = { d.stop() }
        hotkey.onMaybe = { d.getReady() }
        hotkey.onNever = { d.neverMind() }
        hotkey.onTap = { d.tapped() }
        hotkey.onAbort = { d.abort() }
        hotkey.onHandsFree = { d.goHandsFree() }
        hotkey.onEscape = { if d.isActive { d.cancel(); return true }; return false }
        hotkey.onDisturb = { d.disturb() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                if AX.isAllowed, !self.hotkey.isRunning { _ = self.hotkey.start() }
                if !AX.isAllowed, self.hotkey.isRunning { self.hotkey.stop(); SetupWindow.shared.show(onlyMissing: true) }
            }
        }
        _ = AX.isAllowed && hotkey.start()
    }

    func reset() { hotkey.reset() }
    func pause(_ on: Bool) { hotkey.pause(on) }
    func end() { timer?.invalidate(); timer = nil; hotkey.stop() }

    private var monitor: Any?
    /// Hands over the next key press, instead of acting on it.
    func record(_ done: @escaping (Shortcut) -> Void) {
        stopRecording()
        if hotkey.isRunning { hotkey.recorder = done } else {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
                if event.type == .flagsChanged { if event.keyCode == 63, !event.modifierFlags.contains(.function) { done(.fnAlone) }; return event }
                if let e = event.cgEvent { done(Shortcut(e)) }
                return nil
            }
        }
    }
    func stopRecording() { hotkey.recorder = nil; if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
}
