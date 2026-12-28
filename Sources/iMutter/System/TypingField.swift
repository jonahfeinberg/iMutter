import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// The box the person was typing in when they started talking. Only ever changes text that iMutter typed itself.
@MainActor
final class TypingField {
    let pid: pid_t
    var place: Place
    let selection: String
    private(set) var typed = ""
    /// Set when the person types, clicks or leaves. From then on, nothing more is typed.
    private(set) var isDisturbed = false

    let element: AXUIElement?
    /// Where our text starts, for apps that say.
    private var origin: Int?
    private var editsInPlace: Bool
    private let isWeb: Bool
    /// For typing a lot at once in browsers, where key presses are slow.
    private static let pasteAt = 24

    /// Nil when no app is in front.
    init?() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        pid = app.processIdentifier
        let root = AX.app(pid)
        // Electron apps only describe their text boxes when asked to.
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        element = AX.element(root, kAXFocusedUIElementAttribute)
        place = Place(bundle: app.bundleIdentifier ?? "", appName: app.localizedName ?? "")
        let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser"]
        isWeb = browsers.contains(place.bundle) || FileManager.default.fileExists(atPath: (app.bundleURL?.path ?? "") + "/Contents/Frameworks/Electron Framework.framework")
        var chosen = "", start: Int?
        if let element, let range = AX.selection(element) {
            chosen = range.length > 0 ? AX.text(element, kAXSelectedTextAttribute) ?? "" : ""
            start = range.location
            if let all = AX.text(element, kAXValueAttribute) as NSString?, range.location <= all.length {
                let from = max(0, range.location - 200)
                place.before = all.substring(with: NSRange(location: from, length: range.location - from))
                let end = min(all.length, range.location + range.length)
                place.after = all.substring(with: NSRange(location: end, length: min(200, all.length - end)))
                place.nearbyNames = Rules.names(in: all as String)
            }
        }
        selection = chosen
        origin = start
        editsInPlace = !isWeb && start != nil
    }

    var isPassword: Bool { IsSecureEventInputEnabled() || element.flatMap { AX.text($0, kAXSubroleAttribute) } == kAXSecureTextFieldSubrole }

    /// Carries on from text typed a moment ago, so "change Tuesday to Thursday" can reach it.
    func resume(_ old: TypingField) -> Bool {
        guard old.pid == pid, typed.isEmpty, !old.typed.isEmpty, selection.isEmpty, sameBox(old.element) else { return false }
        if let origin, let start = old.origin { guard origin == start + (old.typed as NSString).length, holds(old.typed, at: start) else { return false } } else if old.isDisturbed { return false }
        if origin == nil, old.origin != nil { return false }
        typed = old.typed
        origin = old.origin
        place.before = old.place.before
        place.after = old.place.after
        return true
    }

    /// For checks: writes nowhere, and says what it would have typed.
    static var pretend: ((String) -> Void)?

    func disturb() { isDisturbed = true }

    private func sameBox(_ other: AXUIElement?) -> Bool {
        guard let element, let other else { return element == nil && other == nil }
        return CFEqual(element, other) || (isWeb && AX.text(element, kAXRoleAttribute) == AX.text(other, kAXRoleAttribute))
    }

    var isAppInFront: Bool { Self.pretend != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }

    /// Still in the same app and box.
    var isInFront: Bool {
        if Self.pretend != nil { return true }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        guard element != nil else { return true }
        return sameBox(AX.element(AX.app(pid), kAXFocusedUIElementAttribute))
    }

    /// Back where we left off, even after a click elsewhere.
    func returnIfPossible() -> Bool {
        guard isInFront else { return false }
        if isDisturbed {
            guard let element, let origin, let range = AX.selection(element), range.length == 0, range.location == origin + (typed as NSString).length, holds(typed, at: origin) else { return false }
            isDisturbed = false
        }
        return true
    }

    private func holds(_ text: String, at start: Int) -> Bool {
        guard let element, let all = AX.text(element, kAXValueAttribute) as NSString? else { return false }
        let length = (text as NSString).length
        return start + length <= all.length && all.substring(with: NSRange(location: start, length: length)) == text
    }

    // MARK: Writing

    /// Turns what was typed into `target`, changing as little as possible. Returns false if it had to stop.
    @discardableResult
    func write(_ target: String) async -> Bool {
        guard target != typed else { return true }
        if let pretend = Self.pretend { typed = target; pretend(target); return true }
        guard !isDisturbed, isInFront, !IsSecureEventInputEnabled() else { return false }
        let same = Self.shared(typed, target)
        let old = String(typed.dropFirst(same)), new = String(target.dropFirst(same))
        if old.isEmpty { await type(new); return typed == target }
        let tail = Self.shared(String(old.reversed()), String(new.reversed()))
        // A change further back is made in place when the app allows it, so nothing after it moves.
        if editsInPlace, old.count > 3, replace(from: String(typed.prefix(same)), old: String(old.dropLast(tail)), new: String(new.dropLast(tail)), all: target) { typed = target; return true }
        for _ in old {
            guard !isDisturbed, isInFront else { return false }
            press(kVK_Delete)
            typed.removeLast()
            if !isWeb || typed.count % 4 == 0 { await pause() }
        }
        if isWeb { await pause() }
        await type(new)
        return typed == target
    }

    private static var waiting: (count: Int, items: [NSPasteboardItem])?
    /// Browsers and Electron apps take one key press per letter, but any amount of pasting. The clipboard is put back afterwards.
    private func paste(_ text: String) async -> Bool {
        let board = NSPasteboard.general
        // Two pastes in a row: the clipboard still holds the first one, not what the person copied.
        let saved: [NSPasteboardItem] = Self.waiting?.count == board.changeCount ? Self.waiting!.items : (board.pasteboardItems ?? []).map { old in
            let copy = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers to leave this alone.
        for name in ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType", "org.nspasteboard.AutoGeneratedType"] { item.setString("", forType: .init(name)) }
        guard board.writeObjects([item]) else { return false }
        let mine = board.changeCount
        Self.waiting = (mine, saved)
        press(kVK_ANSI_V, .maskCommand)
        typed += text
        Task {
            // The app reads the clipboard a moment later. If something else was copied meanwhile, that stays.
            try? await Task.sleep(for: .milliseconds(600))
            guard board.changeCount == mine else { return }
            Self.waiting = nil
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        await pause()
        return true
    }

    private func replace(from head: String, old: String, new: String, all target: String) -> Bool {
        guard let element, let origin, holds(typed, at: origin) else { editsInPlace = false; return false }
        let end = origin + (typed as NSString).length
        guard AX.select(element, NSRange(location: origin + (head as NSString).length, length: (old as NSString).length)) else { editsInPlace = false; return false }
        let done = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, new as CFString) == .success
        if done, holds(target, at: origin) { AX.select(element, NSRange(location: origin + (target as NSString).length, length: 0)); return true }
        AX.select(element, NSRange(location: end, length: 0))
        editsInPlace = false
        return false
    }

    /// Takes the selected text's place.
    func replaceSelection(with text: String) async -> Bool {
        guard !isDisturbed, isInFront else { return false }
        if text.isEmpty { press(kVK_Delete); await pause(); return true }
        await type(text)
        return typed == text
    }

    /// Makes pieces of what was typed bold, in apps with a Bold command.
    func bold(_ pieces: [String]) async -> Bool {
        guard let element, let origin, holds(typed, at: origin), isInFront else { return false }
        var worked = true
        for piece in pieces {
            let range = (typed as NSString).range(of: piece, options: .backwards)
            guard range.location != NSNotFound, AX.select(element, NSRange(location: origin + range.location, length: range.length)) else { worked = false; continue }
            try? await Task.sleep(for: .milliseconds(40))
            press(kVK_ANSI_B, .maskCommand)
            try? await Task.sleep(for: .milliseconds(60))
        }
        AX.select(element, NSRange(location: origin + (typed as NSString).length, length: 0))
        return worked
    }

    /// Selects a blank to fill in.
    func select(_ part: String) {
        let range = (typed as NSString).range(of: part)
        if let element, let origin, range.location != NSNotFound, holds(typed, at: origin) { AX.select(element, NSRange(location: origin + range.location, length: range.length)) }
    }

    func pressReturn() { if let pretend = Self.pretend { pretend("⏎") } else { press(kVK_Return) } }

    /// Where a piece of our text is on screen.
    func bounds(of part: NSRange) -> CGRect? {
        guard let element, let origin else { return nil }
        return AX.bounds(element, NSRange(location: origin + part.location, length: part.length))
    }

    /// What our text looks like now, after the person may have fixed something by hand.
    func currentText() -> String? {
        guard let element, let origin, let all = AX.text(element, kAXValueAttribute) as NSString?, origin < all.length else { return nil }
        let before = place.before ?? ""
        let from = max(0, origin - (before as NSString).length)
        guard all.substring(with: NSRange(location: from, length: origin - from)) == before else { return nil }
        var rest = all.substring(from: origin) as NSString
        // Leave out what was already there after the cursor.
        if let after = place.after, !after.isEmpty {
            let old = rest.range(of: after, options: .backwards)
            guard old.location != NSNotFound else { return nil }
            rest = rest.substring(to: old.location) as NSString
        }
        return rest.substring(to: min(rest.length, (typed as NSString).length + 40))
    }

    private static func shared(_ a: String, _ b: String) -> Int { zip(a, b).prefix { $0 == $1 }.count }

    private func pause() async { try? await Task.sleep(for: .milliseconds(isWeb ? 3 : 1)) }

    private func type(_ text: String) async {
        // Return sends the message in chat apps, so new lines there use Shift.
        let plainReturn = place.format == .rich || Place.codeApps.contains(place.bundle)
        if isWeb, text.count >= Self.pasteAt, !isDisturbed, !Task.isCancelled, await paste(text) { return }
        var piece = ""
        func flush() async {
            guard !piece.isEmpty else { return }
            let units = Array(piece.utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: Self.source, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event?.setIntegerValueField(.eventSourceUserData, value: Self.mark)
            event?.postToPid(pid)
            }
            typed += piece
            piece = ""
            await pause()
        }
        for character in text {
            if isDisturbed || Task.isCancelled { return }
            if character.isNewline {
                await flush()
                press(kVK_Return, plainReturn ? [] : .maskShift)
                typed.append(character)
                await pause()
                continue
            }
            if piece.utf16.count + String(character).utf16.count > (isWeb ? 1 : 16) { await flush() }
            piece.append(character)
        }
        guard !isDisturbed else { return }
        await flush()
    }

    /// Marks our own key presses, so the shortcut watcher ignores them.
    nonisolated static let mark: Int64 = 0x694D7574
    private static let source = CGEventSource(stateID: .privateState)
    private func press(_ key: Int, _ flags: CGEventFlags = []) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: Self.source, virtualKey: CGKeyCode(key), keyDown: down)
            event?.flags = flags
            event?.setIntegerValueField(.eventSourceUserData, value: Self.mark)
            event?.postToPid(pid)
        }
    }
}
