import Foundation

/// How one kind of message is written: capitals, punctuation and times. Learned from one sentence the person retypes.
struct WritingStyle: Codable, Identifiable, Hashable, Sendable {
    /// Has one of everything a style can change.
    static let phrase = "Hey Maya! I’m running late, so don’t wait for me. Can you meet at 7:30 PM instead? I think Sam’s coming too."
    static let relaxed = "Hey Maya! I’m running late so don’t wait for me. Can you meet at 7:30pm instead? I think Sam’s coming too"
    static let lowercase = "hey maya! im running late so dont wait for me. can you meet at 7:30pm instead? i think sams coming too"

    var id = UUID()
    var name: String
    var example: String

    private var plain: String { example.replacingOccurrences(of: "’", with: "'") }
    private func has(_ pattern: String) -> Bool { plain.range(of: pattern, options: .regularExpression) != nil }
    var isEmpty: Bool { Phrase.words(example).count < 4 }

    var capitals: Bool { isEmpty || example.first(where: \.isLetter)?.isUppercase == true }
    var capitalI: Bool { isEmpty || !has(#"\bi('?m)?\b"#) }
    var capitalNames: Bool { isEmpty || !has(#"\b(maya|sam'?s)\b"#) }
    var apostrophes: Bool { isEmpty || !has(#"(?i)\b(im|dont|sams)\b"#) }
    var commas: Bool { isEmpty || has(",") }
    var exclamations: Bool { isEmpty || has("!") }
    var questionMarks: Bool { isEmpty || has(#"\?"#) }
    /// Periods between sentences.
    var periods: Bool { isEmpty || has(#"[a-z0-9]\.\s+\w"#) || !has(#"(?i)\bme\s+can\b"#) }
    var lastPeriod: Bool { isEmpty || plain.trimmingCharacters(in: .whitespacesAndNewlines).last.map { ".!?".contains($0) } == true }

    enum Clock: Sendable { case spacedCapital, spaced, joined, joinedCapital, dots }
    var clock: Clock {
        if has(#"\d ?p\.m"#) { return .dots }
        if has(#"\dpm"#) { return .joined }
        if has(#"\dPM"#) { return .joinedCapital }
        return has(#"\d pm"#) ? .spaced : .spacedCapital
    }

    /// Single words the person swapped for their own, like "you" for "u".
    var swaps: [String: String] {
        guard !isEmpty else { return [:] }
        func list(_ s: String) -> [String] { Phrase.words(s.replacingOccurrences(of: #"(\d) ?([aApP])\.?[mM]\b\.?"#, with: "$1", options: .regularExpression)).map(Phrase.bare) }
        let a = list(Self.phrase), b = list(example)
        guard a.count == b.count, zip(a, b).filter(!=).count <= 5 else { return [:] }
        var out: [String: String] = [:]
        for (said, typed) in zip(a, b) where said != typed && !typed.isEmpty && !["maya", "sams", "730"].contains(said) { out[said] = typed }
        return out
    }

    /// What was learned, in words, for showing back to the person.
    var learned: [(String, Bool)] {
        [("Capitals", capitals), ("Capital I", capitalI), ("Names", capitalNames), ("Apostrophes", apostrophes), ("Commas", commas), ("Exclamation marks", exclamations), ("Question marks", questionMarks), ("Last period", lastPeriod)]
    }
    var clockExample: String { Self.time("7", "30", pm: true, clock) }

    static func time(_ hour: String, _ minutes: String, pm: Bool, _ clock: Clock) -> String {
        let t = minutes.isEmpty ? hour : hour + ":" + minutes
        return switch clock { case .spacedCapital: t + (pm ? " PM" : " AM"); case .spaced: t + (pm ? " pm" : " am"); case .joined: t + (pm ? "pm" : "am"); case .joinedCapital: t + (pm ? "PM" : "AM"); case .dots: t + (pm ? " p.m." : " a.m.") }
    }

    static let friends = WritingStyle(name: "Texting", example: lowercase)
    static let email = WritingStyle(name: "Email", example: phrase)
    static let work = WritingStyle(name: "Everything else", example: phrase)

    /// Applies the style. Only looks change, plus any words the person swapped themselves.
    func apply(_ text: String, keeping known: Set<String>, isFinal: Bool) -> String {
        var s = Phrase.replace(#"\b(\d{1,2})(?::(\d\d))? ?([ap])\.?m\b(\.(?=\s+[a-z]|\s*$))?"#, in: text) { p in
            let end = !p[4].isEmpty && self.clock != .dots && p[0].hasSuffix(".") && text.hasSuffix(p[0]) ? "." : ""
            return Self.time(p[1], p[2], pm: p[3].lowercased() == "p", clock) + end
        }
        for (from, to) in swaps { s = Phrase.replace(#"\b"# + from + #"\b(?!['’])"#, in: s) { p in p[0].first!.isUppercase && capitals ? to.prefix(1).uppercased() + to.dropFirst() : to } }
        if !capitals {
            s = Phrase.replace(#"(^|[.!?]\s+|\n(?:- |\d+\. )?)(\p{L})([\p{L}'’]*)"#, in: s) { p in
                let word = p[2] + p[3]
                if known.contains(word) || word == "I" || word.hasPrefix("I'") || word.hasPrefix("I’") || (word.count > 1 && word == word.uppercased()) { return p[0] }
                return (capitalNames && Rules.isName(word)) ? p[0] : p[1] + p[2].lowercased() + p[3]
            }
        }
        if !capitalNames { s = Phrase.replace(#"\b\p{L}[\p{L}]+\b"#, in: s) { p in p[0].first!.isUppercase && p[0] != p[0].uppercased() && !known.contains(p[0]) && Rules.isName(p[0]) ? p[0].lowercased() : nil } }
        if !capitalI { s = Phrase.replace(#"\bI\b(?!\.)"#, in: s) { _ in "i" } }
        if !apostrophes { s = Phrase.replace(#"\b(\w+)['’](m|t|s|re|ll|ve|d)\b"#, in: s) { p in p[1] + p[2] } }
        if !commas { s = s.replacingOccurrences(of: ", ", with: " ") }
        if !exclamations { s = s.replacingOccurrences(of: "!", with: ".") }
        if !questionMarks { s = Phrase.replace(#"\?(\s|$)"#, in: s) { p in p[1] } }
        if !periods { s = Phrase.replace(#"(\p{L}{2,})\.(\s+)(?=\S)"#, in: s) { p in p[1] + p[2] } }
        if isFinal, !lastPeriod, s.hasSuffix("."), !s.hasSuffix(".."), !s.hasSuffix(".m.") { s.removeLast() }
        return s
    }
}
