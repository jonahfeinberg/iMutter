import AppKit
import Carbon.HIToolbox

/// Watches for the talk keys. Holding them talks; tapping twice keeps listening until the next tap.
@MainActor
final class Hotkey {
    var onStart: (_ literal: Bool) -> Void = { _ in }
    var onStop: () -> Void = {}
    /// The keys were only tapped, not held.
    var onTap: () -> Void = {}
    var onHandsFree: () -> Void = {}
    var onEscape: () -> Bool = { false }
    /// The person typed or clicked while talking.
    var onDisturb: () -> Void = {}
    /// Set while the person is choosing new keys. Gets the next key press instead of the app in front.
    var recorder: ((Shortcut) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var held: Shortcut?
    private var isHandsFree = false
    /// The main key is still down from the shortcut, even if a modifier was let go first.
    private var stuckKey: Int?
    private var pressedAt = 0.0, tappedAt = 0.0
    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown]
        let mask = kinds.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, me in
            let hotkey = Unmanaged<Hotkey>.fromOpaque(me!).takeUnretainedValue()
            let swallow = MainActor.assumeIsolated { hotkey.handle(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: me) else { return false }
        tap = made
        source = CFMachPortCreateRunLoopSource(nil, made, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: made, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        reset()
    }

    /// Dictation ended some other way.
    func reset() { held = nil; isHandsFree = false }

    /// True to keep the event from reaching the app in front.
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == TypingField.mark { return false }
        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown, .rightMouseDown:
            // Pressing a button on iMutter's own message isn't leaving.
            if !Overlay.shared.isOverMessage { onDisturb() }
            return false
        case .flagsChanged:
            if let held, !held.isHeld(event.flags) { release(now) }
            return false
        case .keyDown:
            let pressed = Shortcut(event), again = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if let recorder {
                if !again { stuckKey = pressed.key; recorder(pressed) }
                return true
            }
            let c = Settings.shared.choices, isLiteral = c.usesLiteralKey && pressed == c.literalKey
            if pressed == c.talkKey || isLiteral {
                if held != nil || again { return true }
                held = pressed
                stuckKey = pressed.key
                pressedAt = now
                if isHandsFree { reset(); onStop(); return true }
                if now - tappedAt < 0.4 { isHandsFree = true; onHandsFree(); return true }
                onStart(isLiteral)
                return true
            }
            if pressed.key == stuckKey, held != nil || again { return true }
            if pressed.key == kVK_Escape, onEscape() { reset(); return true }
            onDisturb()
            return false
        case .keyUp:
            guard Int(event.getIntegerValueField(.keyboardEventKeycode)) == stuckKey else { return false }
            stuckKey = nil
            if held != nil { release(now) }
            return true
        default: return false
        }
    }

    private func release(_ now: Double) {
        held = nil
        if isHandsFree { return }
        if now - pressedAt < 0.25 { tappedAt = now; onTap() } else { onStop() }
    }
}
