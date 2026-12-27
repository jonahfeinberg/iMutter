import AppKit
import Carbon.HIToolbox

/// Watches for the talk keys. Holding them talks; tapping twice keeps listening until the next tap.
@MainActor
final class Hotkey {
    var onStart: (_ literal: Bool) -> Void = { _ in }
    var onStop: () -> Void = {}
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
    func reset() { held = nil; isHandsFree = false; pending?.cancel(); pending = nil }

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
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            self.onStart(isLiteral)
        }
    }

    private func release(_ now: Double) {
        held = nil
        if pending != nil { pending?.cancel(); pending = nil; tappedAt = now; return }
        if isHandsFree { return }
        if now - pressedAt < 0.25 { tappedAt = now; onTap() } else { onStop() }
    }
}
