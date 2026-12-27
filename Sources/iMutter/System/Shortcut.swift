import AppKit
import Carbon.HIToolbox

/// A key the person holds to talk, with any modifiers.
struct Shortcut: Codable, Hashable, Sendable {
    var key: Int
    var fn = false, control = false, option = false, shift = false, command = false

    static let talk = Shortcut(key: kVK_Space, fn: true)
    /// Fn (the globe key) with nothing else.
    static let fnAlone = Shortcut(key: kVK_Function)
    static let literal = Shortcut(key: kVK_Space, fn: true, shift: true)

    var isFnAlone: Bool { key == kVK_Function }

    init(key: Int, fn: Bool = false, control: Bool = false, option: Bool = false, shift: Bool = false, command: Bool = false) {
        (self.key, self.fn, self.control, self.option, self.shift, self.command) = (key, fn, control, option, shift, command)
    }

    init(_ event: CGEvent) {
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode)), f = event.flags
        // macOS says Fn is down for these keys even when it isn't.
        self.init(key: key, fn: f.contains(.maskSecondaryFn) && !Self.functionKeys.keys.contains(key) && !Self.arrows.keys.contains(key), control: f.contains(.maskControl), option: f.contains(.maskAlternate), shift: f.contains(.maskShift), command: f.contains(.maskCommand))
    }

    private static let functionKeys = [kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19"]
    private static let arrows = [kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_ForwardDelete: "Del"]
    private static let named = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_ANSI_Grave: "`", kVK_Function: "Fn"]

    var keyName: String {
        if let name = Self.named[key] ?? Self.functionKeys[key] ?? Self.arrows[key] { return name }
        // The letter on this person's own keyboard layout.
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(key)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, letters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &letters) }
        return status == noErr && length > 0 ? String(utf16CodeUnits: letters, count: length).uppercased() : "Key \(key)"
    }

    var labels: [String] { [(fn, "Fn"), (control, "Control"), (option, "Option"), (shift, "Shift"), (command, "Command")].filter(\.0).map(\.1) + [keyName] }
    /// "Fn and Space"
    var words: String { labels.count > 2 ? labels.dropLast().joined(separator: ", ") + " and " + labels.last! : labels.joined(separator: " and ") }

    /// Why this can't be used, or nil when it's fine.
    var problem: String? {
        if isFnAlone { return nil }
        if key == kVK_Escape { return "Esc is for canceling." }
        if !fn, !control, !option, !command, Self.functionKeys[key] == nil { return "Add Fn, Control, Option or Command, or you couldn’t type that key anymore." }
        if command, !control, !option, !fn { return "Apps already use that one. Try adding Option or Control." }
        if option, !control, !command, !fn, Self.named[key] == nil, Self.functionKeys[key] == nil { return "Option with that key types a symbol. Try adding Control." }
        return nil
    }

    /// Everything that has to stay down while talking is still down.
    func isHeld(_ f: CGEventFlags) -> Bool {
        (!(fn || isFnAlone) || f.contains(.maskSecondaryFn)) && (!control || f.contains(.maskControl)) && (!option || f.contains(.maskAlternate)) && (!command || f.contains(.maskCommand))
    }
}
