import Foundation

enum Phrase {
    static func words(_ s: String) -> [Substring] { s.split { $0.isWhitespace } }
    /// Only letters and digits, lowercased, for comparing words.
    static func bare<S: StringProtocol>(_ s: S) -> String { String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }

    /// Everything after the first `count` words, with its spacing.
    static func dropping(words count: Int, from s: String) -> String {
        var left = count, inWord = false
        for i in s.indices {
            if s[i].isWhitespace { inWord = false; continue }
            if !inWord { if left == 0 { return String(s[i...]) }; left -= 1; inWord = true }
        }
        return ""
    }

    static func join(_ a: String, _ b: String) -> String {
        if a.isEmpty || b.isEmpty { return a + b }
        return a.last!.isWhitespace || ",.!?;:)".contains(b.first!) ? a + b : a + " " + b
    }

    /// Making a pattern takes longer than using it.
    nonisolated(unsafe) private static let made = NSCache<NSString, NSRegularExpression>()

    static func replace(_ pattern: String, in s: String, _ make: ([String]) -> String?) -> String {
        guard let regex = made.object(forKey: pattern as NSString) ?? (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])) else { return s }
        made.setObject(regex, forKey: pattern as NSString)
        let ns = s as NSString
        var out = "", at = 0
        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let parts = (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
            guard let new = make(parts) else { continue }
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at)) + new
            at = m.range.location + m.range.length
        }
        return out + ns.substring(from: at)
    }

    static func matches(_ pattern: String, _ s: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 0..<a.count {
            var last = row[0]
            row[0] = i + 1
            for j in 0..<b.count {
                let keep = row[j + 1]
                row[j + 1] = min(row[j + 1] + 1, row[j] + 1, last + (a[i] == b[j] ? 0 : 1))
                last = keep
            }
        }
        return row[b.count]
    }
}
