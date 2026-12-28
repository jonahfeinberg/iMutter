import AppKit
import ApplicationServices

/// Finds a button, link or anything else that can be clicked by its name, and clicks it.
@MainActor
enum Clicker {
    struct Target: @unchecked Sendable {
        let element: AXUIElement, name: String, role: String, frame: CGRect, score: Int
        /// Close, but it does something serious, so its whole name has to be said.
        var isUnsure: Bool { score < 50 }
    }

    private nonisolated static let roles: Set<String> = [kAXButtonRole, "AXLink", kAXCheckBoxRole, kAXRadioButtonRole, kAXMenuItemRole, kAXMenuButtonRole, kAXPopUpButtonRole, kAXMenuBarItemRole, kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, kAXDisclosureTriangleRole, "AXSwitch", "AXTab", "AXSearchField", kAXRowRole, kAXCellRole, "AXToggle"]
    private nonisolated static let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXChildrenAttribute]
    /// These have to be said exactly, so nothing gets deleted or bought by a word that's only close.
    private nonisolated static let serious = #"\b(?:delete|erase|remove|trash|discard|reset|format|buy|pay|purchase|order|checkout|subscribe|unsubscribe|send|post|publish|submit|transfer|donate|quit|sign out|log ?out|block|report|uninstall|cancel)\b"#

    /// The best match in the window that's in front, or in the menu bar.
    static func find(_ name: String) async -> Target? {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return nil }
        let pid = front.processIdentifier
        return await Task.detached(priority: .userInitiated) { look(name, pid) }.value
    }

    private nonisolated static func look(_ said: String, _ pid: pid_t) -> Target? {
        let root = AX.app(pid)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let window = AX.element(root, kAXFocusedWindowAttribute) ?? AX.element(root, kAXMainWindowAttribute) else { return AX.element(root, kAXMenuBarAttribute).flatMap { best(said, gather($0, nil, deepest: 1)) } }
        let hit = best(said, gather(window, AX.frame(window), deepest: 60))
        if let hit, !hit.isUnsure { return hit }
        return AX.element(root, kAXMenuBarAttribute).flatMap { best(said, gather($0, nil, deepest: 1)) } ?? hit
    }

    private struct Found { var element: AXUIElement, role: String, names: [String], frame: CGRect }

    private nonisolated static func gather(_ root: AXUIElement, _ area: CGRect?, deepest: Int) -> [Found] {
        var out: [Found] = [], queue: [(AXUIElement, Int, Int?)] = [(root, 0, nil)], i = 0
        let end = Date().addingTimeInterval(2)
        while i < queue.count, i < 9000, Date() < end {
            let (now, depth, owner) = queue[i]
            i += 1
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(now, names as CFArray, [], &values) == .success, let v = values as? [AnyObject], v.count == names.count else { continue }
            let role = v[0] as? String ?? "", subrole = v[1] as? String ?? ""
            if role == kAXScrollBarRole || subrole == kAXSecureTextFieldSubrole { continue }
            var at = CGPoint.zero, size = CGSize.zero
            if CFGetTypeID(v[7]) == AXValueGetTypeID() { AXValueGetValue(v[7] as! AXValue, .cgPoint, &at) }
            if CFGetTypeID(v[8]) == AXValueGetTypeID() { AXValueGetValue(v[8] as! AXValue, .cgSize, &size) }
            let frame = CGRect(origin: at, size: size)
            // What can be typed in is known by its label, never by what's in it.
            let isField = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"].contains(role)
            let texts = [v[2], v[3], isField ? "" as NSString : v[4], v[6], v[5]].compactMap { $0 as? String }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0.count < 200 }
            var mine = owner
            if roles.contains(role), v[9] as? Bool != false {
                // Off the page, or hidden.
                let isSeen = size.width > 2 && size.height > 2 && (area?.intersects(frame) ?? true)
                if isSeen { out.append(Found(element: now, role: role, names: texts, frame: frame)); mine = out.count - 1 }
            } else if role == kAXStaticTextRole || role == kAXImageRole || role == "AXHeading", let owner { out[owner].names += texts }
            // Menus that aren't open would all match too.
            if role == kAXMenuRole, depth > 0, size.height < 2 { continue }
            if depth < deepest, let children = v[10] as? [AXUIElement] { queue += children.prefix(600).map { ($0, depth + 1, mine) } }
        }
        return out
    }

    private nonisolated static func best(_ said: String, _ all: [Found]) -> Target? {
        let kinds: [(String, Set<String>)] = [("button", [kAXButtonRole, kAXMenuButtonRole, kAXPopUpButtonRole, "AXLink"]), ("link", ["AXLink"]), ("tab", [kAXRadioButtonRole, "AXTab"]), ("checkbox", [kAXCheckBoxRole]), ("menu", [kAXMenuButtonRole, kAXPopUpButtonRole, kAXMenuBarItemRole]), ("box", [kAXCheckBoxRole, kAXTextFieldRole, kAXTextAreaRole, "AXSearchField", kAXComboBoxRole]), ("field", [kAXTextFieldRole, kAXTextAreaRole, "AXSearchField", kAXComboBoxRole]), ("bar", [kAXTextFieldRole, "AXSearchField", kAXComboBoxRole]), ("icon", []), ("option", []), ("switch", ["AXSwitch", kAXCheckBoxRole])]
        let kind = kinds.first { said.lowercased().hasSuffix(" " + $0.0) }, short = kind.map { String(said.dropLast($0.0.count + 1)) }
        var top: Target?
        for one in all {
            var score = names(one.names, said)
            if let kind, let short { score = max(score, names(one.names, short) + (kind.1.contains(one.role) ? 6 : -6)) }
            // Whole rows are the last thing anyone means.
            if one.role == kAXRowRole || one.role == kAXCellRole { score -= 8 }
            if score > (top?.score ?? 39) { top = Target(element: one.element, name: one.names.first ?? said, role: one.role, frame: one.frame, score: score) }
        }
        return top
    }

    /// How well a name fits what was said, up to 100. Under 50 isn't good enough.
    nonisolated static func names(_ names: [String], _ said: String) -> Int {
        func words(_ s: String) -> [String] { s.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "&", with: " and ").split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["the", "a", "an"].contains($0) } }
        let want = words(said), wanted = want.joined()
        guard !wanted.isEmpty else { return 0 }
        var top = 0
        for (i, name) in names.prefix(12).enumerated() {
            let have = words(name), joined = have.joined()
            guard !joined.isEmpty else { continue }
            var score = 0
            if joined == wanted { score = 100 } else {
                let isSerious = Phrase.matches(serious, name)
                if have.count > want.count, have.count <= 14, let at = (0...(have.count - want.count)).first(where: { Array(have[$0..<$0 + want.count]) == want }) { score = isSerious ? 46 : (at == 0 ? 82 : 70) - min(have.count - want.count, 10) } else if !isSerious, wanted.count > 4, abs(joined.count - wanted.count) < 2, Phrase.distance(joined, wanted) <= 1 { score = 66 } else if !isSerious, wanted.count > 4, have.count == want.count, zip(have, want).allSatisfy({ Rules.sound($0) == Rules.sound($1) }) { score = 58 }
            }
            // Its own name counts for more than small print.
            top = max(top, score - (i > 0 && score < 100 ? 4 : 0))
        }
        return top
    }

    static func click(_ target: Target) -> Bool {
        let e = target.element
        if [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"].contains(target.role) { return AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success || mouse(target.frame) }
        var actions: CFArray?
        AXUIElementCopyActionNames(e, &actions)
        if (actions as? [String])?.contains(kAXPressAction) == true {
            let result = AXUIElementPerformAction(e, kAXPressAction as CFString)
            // Some buttons open something and don't answer until it closes, and some answer with an error after they worked. A second click would undo the first.
            if ![.actionUnsupported, .notImplemented, .invalidUIElement].contains(result) { return result != .failure }
        }
        return mouse(target.frame)
    }

    /// A real click, for things that only listen to the mouse. The pointer goes back to where it was.
    private static func mouse(_ frame: CGRect) -> Bool {
        let spot = CGPoint(x: frame.midX, y: frame.midY), old = CGEvent(source: nil)?.location
        guard frame.width > 2, frame.height > 2, let front = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        // Only if that app is what's really there.
        var under: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(spot.x), Float(spot.y), &under) == .success, let under, AXUIElementGetPid(under, &pid) == .success, pid == front || NSRunningApplication(processIdentifier: pid)?.activationPolicy == .prohibited else { return false }
        for kind in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: spot, mouseButton: .left)
            event?.setIntegerValueField(.eventSourceUserData, value: TypingField.mark)
            event?.post(tap: .cghidEventTap)
        }
        if let old { CGWarpMouseCursorPosition(old) }
        return true
    }
}
