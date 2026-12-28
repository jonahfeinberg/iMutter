import AppKit
import ApplicationServices

/// What's around the person while they talk: the website, the kind of box, and unusual words that are showing.
/// It's read when they start talking, used for that one dictation, and never saved.
struct Screen: Sendable {
    enum Box: Sendable { case text, search, address, email }
    var site = ""
    var box = Box.text
    var text = ""

    private struct Holder: @unchecked Sendable { let element: AXUIElement }

    /// Reads in the background, and gives up after a moment in apps with a lot on screen.
    static func read(_ element: AXUIElement?, pid: pid_t) async -> Screen {
        // Our own windows can only be read on the main thread, and there's nothing to learn from them.
        guard pid != getpid() else { return Screen() }
        let start = element.map(Holder.init)
        return await Task.detached(priority: .userInitiated) { look(start?.element, pid) }.value
    }

    private static let shown = [kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXChildrenAttribute, "AXVisibleChildren"]

    static func look(_ focused: AXUIElement?, _ pid: pid_t) -> Screen {
        var screen = Screen(), pieces: [String] = [], count = 0, size = 0
        let end = Date().addingTimeInterval(0.9), app = AX.app(pid)
        let window = AX.element(app, kAXFocusedWindowAttribute)
        if let window, let title = AX.text(window, kAXTitleAttribute) { pieces.append(title) }

        // Up from the box, to find the page it's on.
        var above: [AXUIElement] = [], at = focused, page: AXUIElement?
        while let now = at, above.count < 40, Date() < end {
            above.append(now)
            if AX.text(now, kAXRoleAttribute) == "AXWebArea" { page = now }
            at = AX.element(now, kAXParentAttribute)
        }
        if let page, let url = AX.value(page, kAXURLAttribute) as? URL { screen.site = url.host() ?? "" }
        if let focused {
            let about = [kAXSubroleAttribute, kAXPlaceholderValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, "AXDOMIdentifier"].compactMap { AX.text(focused, $0) }.joined(separator: " ")
            screen.box = kind(about, isOutsidePage: page == nil && AX.text(focused, kAXRoleAttribute) == kAXTextFieldRole)
        }

        // Down from the closest things first, so a long page doesn't use up the time.
        var visited = Set<AXUIElement>()
        func gather(_ root: AXUIElement) {
            var queue = [(root, 0)], i = 0
            while i < queue.count, count < 2500, size < 14_000, Date() < end {
                let (now, depth) = queue[i]
                i += 1
                guard visited.insert(now).inserted else { continue }
                count += 1
                var out: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(now, shown as CFArray, [], &out) == .success, let values = out as? [AnyObject], values.count == shown.count else { continue }
                let role = values[0] as? String ?? ""
                if values[1] as? String == kAXSecureTextFieldSubrole || role == kAXMenuBarRole || role == kAXScrollBarRole { continue }
                for case let s as String in values[2...4] where s.count > 2 { let part = String(s.suffix(4000)); pieces.append(part); size += part.count }
                if depth < 40, let children = (values[6] as? [AXUIElement]) ?? (values[5] as? [AXUIElement]) { queue += children.prefix(400).map { ($0, depth + 1) } }
            }
        }
        for one in above where one != window { gather(one) }
        if let window { gather(window) }
        screen.text = pieces.joined(separator: "\n")
        return screen
    }

    static func kind(_ about: String, isOutsidePage: Bool = false) -> Box {
        if Phrase.matches(#"\be-?mail( address)?\b|\brecipients?\b"#, about), !Phrase.matches(#"\b(body|message|write|compose|search)\b"#, about) { return .email }
        if Phrase.matches(#"\burl\b|\blink\b|website|web address|address and search|address bar|smart search"#, about) { return .address }
        return Phrase.matches(#"search|find\b"#, about) ? .search : .text
    }

    /// The website and app themselves, like Notion or Figma.
    func owners(app: String) -> [String] {
        let parts = site.split(separator: ".").map(String.init)
        let name = parts.count > 1 ? parts[parts.count - 2] : ""
        return (site.isEmpty ? [] : [site.hasPrefix("www.") ? String(site.dropFirst(4)) : site]) + (name.count > 3 ? [name.prefix(1).uppercased() + name.dropFirst()] : []) + (app.count > 3 && !app.contains(" ") ? [app] : [])
    }

    // MARK: Unusual words

    /// Names, addresses, handles, file names and code words. Ordinary words are left out, since those are heard right anyway.
    @MainActor
    static func terms(in text: String) -> [String] {
        var out: [String] = [], seen = Set<String>()
        func add(_ s: String) { if s.count > 2, s.count < 48, seen.insert(s).inserted { out.append(s) } }
        func each(_ pattern: String, _ use: (String) -> Void) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) { if let r = Range(m.range, in: text) { use(String(text[r])) } }
        }
        each(#"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+"#, add)
        each(#"(?i)\b(?:[a-z0-9-]+\.)+(?:com|org|net|io|dev|edu|gov|app|co|ai|me|tv|us|uk|ca|info|xyz|gg|ink|place|studio|design)\b"#) { let s = $0.lowercased(); add(s.hasPrefix("www.") ? String(s.dropFirst(4)) : s) }
        each(#"\b[A-Za-z][A-Za-z0-9_-]*\.(?:swift|py|js|ts|tsx|jsx|html|css|json|md|txt|pdf|docx?|xlsx?|csv|png|jpe?g|java|cpp|c|h|rb|go|rs|sh|zip|mov|mp4)\b"#) {
            add($0)
            // People often leave the ending off.
            let stem = String($0[..<$0.lastIndex(of: ".")!])
            if stem.dropFirst().contains(where: \.isUppercase) { add(stem) }
        }
        each(#"\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b|\b[a-z]+(?:[A-Z][a-z0-9]+)+\b"#, add)
        each(#"(?<![\w.])@[A-Za-z][\w.]{2,}"#, add)
        // Capitals in the middle, such as iMutter or GitHub, and names.
        var checked = 0
        for word in text.split(whereSeparator: { !$0.isLetter && !"'’-".contains($0) }).map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: "'’-")) }) where word.count > 2 && word.count < 24 && word.contains(where: \.isUppercase) {
            var word = word
            for end in ["'s", "’s"] where word.hasSuffix(end) { word.removeLast(2) }
            guard word.count > 2, !seen.contains(word), out.count < 160, checked < 600 else { continue }
            checked += 1
            let inside = word.dropFirst()
            if inside.contains(where: \.isUppercase), inside.contains(where: \.isLowercase) { if !word.contains("-") { add(word) }; continue }
            if inside.allSatisfy({ $0.isLowercase || "'’-".contains($0) }), word.first!.isUppercase, Rules.isName(word) { add(word) }
        }
        return out
    }
}
