import AppKit
import ApplicationServices

/// Small helpers for reading other apps through Accessibility.
enum AX {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func app(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)  // Never hang on an app that isn't answering.
        return app
    }

    static func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var out: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    static func element(_ parent: AXUIElement, _ name: String) -> AXUIElement? {
        guard let found = value(parent, name), CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return (found as! AXUIElement)
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    /// Where a window is, in screen coordinates from the top left.
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let at = value(element, kAXPositionAttribute), let big = value(element, kAXSizeAttribute), CFGetTypeID(at) == AXValueGetTypeID(), CFGetTypeID(big) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(at as! AXValue, .cgPoint, &origin), AXValueGetValue(big as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func text(_ element: AXUIElement, _ name: String) -> String? { value(element, name) as? String }

    static func selection(_ element: AXUIElement) -> NSRange? {
        guard let found = value(element, kAXSelectedTextRangeAttribute), CFGetTypeID(found) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(found as! AXValue, .cfRange, &range) ? NSRange(location: range.location, length: range.length) : nil
    }

    @discardableResult
    static func select(_ element: AXUIElement, _ range: NSRange) -> Bool {
        var r = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &r) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    /// Where some text is on screen, in AppKit coordinates.
    static func bounds(_ element: AXUIElement, _ range: NSRange) -> CGRect? {
        var r = CFRange(location: range.location, length: range.length), out: AnyObject?, rect = CGRect.zero
        guard let value = AXValueCreate(.cfRange, &r),
              AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, value, &out) == .success,
              let out, CFGetTypeID(out) == AXValueGetTypeID(), AXValueGetValue(out as! AXValue, .cgRect, &rect), rect.width > 0 || rect.height > 0,
              let screen = NSScreen.screens.first else { return nil }
        return CGRect(x: rect.minX, y: screen.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }
}
