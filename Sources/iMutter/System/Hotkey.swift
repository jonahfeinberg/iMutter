import AppKit
import Carbon.HIToolbox

/// Watches for Fn-Space. Holding it talks; tapping it twice keeps listening until the next tap.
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

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isDown = false, isHandsFree = false
    /// Space is still held from the shortcut, even if Fn was let go first.
    private var holdsSpace = false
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
        isDown = false
        isHandsFree = false
    }

    /// Dictation ended some other way.
    func reset() { isDown = false; isHandsFree = false }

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
            if isDown, !event.flags.contains(.maskSecondaryFn) { release(now) }
            return false
        case .keyDown:
            let key = Int(event.getIntegerValueField(.keyboardEventKeycode)), flags = event.flags
            if key == kVK_Space, flags.contains(.maskSecondaryFn), flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) {
                if isDown || event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return true }
                holdsSpace = true
                isDown = true
                pressedAt = now
                if isHandsFree { isHandsFree = false; isDown = false; onStop(); return true }
                if now - tappedAt < 0.4 { isHandsFree = true; onHandsFree(); return true }
                onStart(flags.contains(.maskShift))
                return true
            }
            if key == kVK_Space, isDown || (holdsSpace && event.getIntegerValueField(.keyboardEventAutorepeat) != 0) { return true }
            if key == kVK_Escape, onEscape() { reset(); return true }
            onDisturb()
            return false
        case .keyUp:
            guard Int(event.getIntegerValueField(.keyboardEventKeycode)) == kVK_Space, holdsSpace else { return false }
            holdsSpace = false
            if isDown { release(now) }
            return true
        default: return false
        }
    }

    private func release(_ now: Double) {
        isDown = false
        if isHandsFree { return }
        if now - pressedAt < 0.25 { tappedAt = now; onTap() } else { onStop() }
    }
}
