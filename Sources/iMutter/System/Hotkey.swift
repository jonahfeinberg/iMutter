import AppKit
import Carbon.HIToolbox

/// Watches for the talk keys. Holding them talks; tapping twice keeps listening until the next tap.
@MainActor
final class Hotkey {
    var onStart: (_ literal: Bool) -> Void = { _ in }
    var onStop: () -> Void = {}
    /// Fn is down, and it might be to talk. Then maybe it wasn't.
    var onMaybe: () -> Void = {}, onNever: () -> Void = {}
    /// The keys were only tapped, not held.
    var onTap: () -> Void = {}
    /// The keys turned out to be part of another shortcut.
    var onAbort: () -> Void = {}
    var onHandsFree: () -> Void = {}
    var onEscape: () -> Bool = { false }
    /// The person typed or clicked while talking.
    var onDisturb: () -> Void = {}
    /// Set while the person is choosing new keys. Gets the next key press instead of the app in front.
    var recorder: ((Shortcut) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Clicks are only looked at. macOS doesn't hold them back for iMutter, so they're never slow.
    private var clicks: CFMachPort?
    private var clickSource: CFRunLoopSource?
    private var isPaused = false
    private var held: Shortcut?
    private var isHandsFree = false
    /// The main key is still down from the shortcut, even if a modifier was let go first.
    private var stuckKey: Int?
    private var pressedAt = 0.0, tappedAt = 0.0
    /// Fn alone waits a moment, in case it's the start of something like Fn + Delete.
    private var pending: Task<Void, Never>?
    /// Fn went down and up with nothing else, while choosing new keys.
    private var fnIsRecorded = false
    static let patience = 0.12
    private static let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    private static let globe = 179
    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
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
        let downs = CGEventMask(1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.rightMouseDown.rawValue)
        clicks = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: downs, callback: { _, type, event, me in
            let hotkey = Unmanaged<Hotkey>.fromOpaque(me!).takeUnretainedValue()
            MainActor.assumeIsolated { hotkey.clicked(type, event) }
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        if let clicks {
            clickSource = CFMachPortCreateRunLoopSource(nil, clicks, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), clickSource, .commonModes)
            CGEvent.tapEnable(tap: clicks, enable: true)
        }
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let clicks { CGEvent.tapEnable(tap: clicks, enable: false); CFMachPortInvalidate(clicks) }
        if let clickSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), clickSource, .commonModes) }
        (tap, source, clicks, clickSource, isPaused) = (nil, nil, nil, nil, false)
        reset()
    }

    /// While iMutter's own menu is open, the keys are for the menu. Not in the middle of holding them, or the letting go would be missed.
    func pause(_ on: Bool) {
        guard let tap, on != isPaused, !on || (held == nil && pending == nil && stuckKey == nil) else { return }
        isPaused = on
        CGEvent.tapEnable(tap: tap, enable: !on)
    }

    private func clicked(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let clicks { CGEvent.tapEnable(tap: clicks, enable: true) }; return }
        // Pressing a button on iMutter's own message isn't leaving.
        if event.getIntegerValueField(.eventSourceUserData) != TypingField.mark, !Overlay.shared.isAt(event.location) { onDisturb() }
    }

    /// Dictation ended some other way.
    func reset() { held = nil; isHandsFree = false; if pending != nil { pending?.cancel(); pending = nil; onNever() } }

    /// True to keep the event from reaching the app in front.
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == TypingField.mark { return false }
        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap, !isPaused { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .flagsChanged:
            if let held, !held.isHeld(event.flags) { release(now) }
            fnChanged(event, now)
            return false
        case .keyDown:
            let pressed = Shortcut(event), again = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if let recorder {
                fnIsRecorded = false
                if pressed.key == Self.globe { return true }
                if !again { stuckKey = pressed.key; recorder(pressed) }
                return true
            }
            let c = Settings.shared.choices, isLiteral = c.usesLiteralKey && pressed == c.literalKey
            // The Mac adds this one by itself when Fn is tapped.
            if pressed.key == Self.globe, usesFnAlone { return true }
            if held?.isFnAlone == true {
                // Fn was the start of something else.
                let isOurs = pressed == c.talkKey || isLiteral
                if pending != nil || isOurs || now - pressedAt < 0.6 {
                    if pending == nil { isHandsFree = false; onAbort() }
                    reset()
                    if !isOurs { tappedAt = 0 }
                }
            }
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
            let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
            if key == Self.globe, usesFnAlone || recorder != nil { return true }
            guard key == stuckKey else { return false }
            stuckKey = nil
            if held != nil { release(now) }
            return true
        default: return false
        }
    }

    private var usesFnAlone: Bool { let c = Settings.shared.choices; return c.talkKey.isFnAlone || (c.usesLiteralKey && c.literalKey.isFnAlone) }

    /// Fn by itself never sends a key press, only a change of modifiers.
    private func fnChanged(_ event: CGEvent, _ now: Double) {
        let isDown = event.flags.contains(.maskSecondaryFn), isFn = Int(event.getIntegerValueField(.keyboardEventKeycode)) == kVK_Function, isAlone = event.flags.isDisjoint(with: Self.modifiers)
        if let recorder {
            if isFn, isDown { fnIsRecorded = isAlone } else if isFn, fnIsRecorded { fnIsRecorded = false; recorder(.fnAlone) } else if !isAlone { fnIsRecorded = false }
            return
        }
        guard isFn, isDown, isAlone, held == nil, usesFnAlone else { return }
        let isLiteral = !Settings.shared.choices.talkKey.isFnAlone
        held = .fnAlone
        pressedAt = now
        if isHandsFree { reset(); onStop(); return }
        if now - tappedAt < 0.4 { isHandsFree = true; onStart(isLiteral); onHandsFree(); return }
        onMaybe()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            self.onStart(isLiteral)
        }
    }

    private func release(_ now: Double) {
        held = nil
        if pending != nil { pending?.cancel(); pending = nil; tappedAt = now; onNever(); return }
        if isHandsFree { return }
        if now - pressedAt < 0.25 { tappedAt = now; onTap() } else { onStop() }
    }
}
