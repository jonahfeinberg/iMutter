import Foundation
import NaturalLanguage

/// Phrases that were heard wrong once, so they come out right from then on.
enum Phrases {
    private static let trim = CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines)

    /// What changed between what was typed and what the person wanted, in pieces short enough to remember.
    @MainActor static func changes(from old: String, to new: String) -> [KnownPhrase] {
        let a = Phrase.words(old).map(String.init), b = Phrase.words(new).map(String.init)
        guard !a.isEmpty, !b.isEmpty, a.count < 600, b.count < 600 else { return [] }
        func bare(_ s: String) -> String { let t = s.trimmingCharacters(in: trim).replacingOccurrences(of: "’", with: "'"); return isMixed(t) ? t : t.lowercased() }
        // Lines the words up. Whatever doesn't line up was changed.
        var long = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in a.indices.reversed() { for j in b.indices.reversed() { long[i][j] = bare(a[i]) == bare(b[j]) ? long[i + 1][j + 1] + 1 : max(long[i + 1][j], long[i][j + 1]) } }
        var out: [KnownPhrase] = [], i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, bare(a[i]) == bare(b[j]) { i += 1; j += 1; continue }
            var from = i, to = j
            while i < a.count || j < b.count {
                if i < a.count, j < b.count, bare(a[i]) == bare(b[j]) { break }
                if j >= b.count || (i < a.count && long[i + 1][j] >= long[i][j + 1]) { i += 1 } else { j += 1 }
            }
            // Something added or taken out isn't something heard wrong.
            guard i > from, j > to, i - from <= 8, j - to <= 8 else { continue }
            var end = i, last = j
            // One everyday word, like "there", can't be changed everywhere. It needs the word next to it.
            let isPlain = a[from..<i].allSatisfy { let w = $0.trimmingCharacters(in: trim); return !Rules.isUnknown(w) || w.count < 3 } && (i - from == 1 || a[from..<i].joined().count < 6)
            if isPlain {
                if i < a.count, j < b.count { (end, last) = (i + 1, j + 1) } else if from > 0, to > 0 { (from, to) = (from - 1, to - 1) } else { continue }
            }
            var heard = a[from..<end].joined(separator: " ").trimmingCharacters(in: trim), meant = b[to..<last].joined(separator: " ").trimmingCharacters(in: trim)
            guard !heard.isEmpty, !meant.isEmpty, heard != meant else { continue }
            // The capital at the start of a sentence isn't part of it.
            if from == 0 || a[from - 1].last.map({ ".?!".contains($0) }) == true { (heard, meant) = (small(heard), small(meant)) }
            if !out.contains(where: { $0.heard.lowercased() == heard.lowercased() }) { out.append(KnownPhrase(heard: heard, meant: meant)) }
        }
        return out
    }

    private static let dates: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    /// It sounds the same, so it was probably heard wrong. "Tuesday" to "Thursday" is more likely a change of plans, and that shouldn't happen every time.
    @MainActor static func wasMisheard(_ one: KnownPhrase, raw: String) -> Bool {
        func plain(_ s: String) -> [String] { Phrase.words(s).map { $0.lowercased().trimmingCharacters(in: trim).replacingOccurrences(of: "’", with: "'") }.filter { !$0.isEmpty } }
        func digits(_ s: String) -> String { s.filter(\.isNumber) }
        // If the cleaning put it there, it wasn't heard at all.
        guard (" " + plain(raw).joined(separator: " ") + " ").contains(" " + plain(one.heard).joined(separator: " ") + " "), digits(one.heard) == digits(one.meant) else { return false }
        /// Only the sounds that aren't vowels.
        func bones(_ s: [String]) -> String { Rules.sound(s.joined().filter(\.isLetter)).filter { !"aeiou".contains($0) }.reduce(into: "") { if $0.last != $1 { $0.append($1) } } }
        let from = plain(one.heard), to = plain(one.meant), a = bones(from), b = bones(to)
        guard !a.isEmpty, !b.isEmpty else { return false }
        // Names and other words of their own are heard a little differently every time.
        let isSpecial = one.meant.split(whereSeparator: \.isWhitespace).contains { let w = $0.trimmingCharacters(in: trim), low = w.lowercased(); return !from.contains(low) && !dates.contains(low) && (isMixed(w) || Rules.isUnknown(w) || (w.first?.isUppercase == true && Rules.isName(w))) }
        if isSpecial { return a == b || (min(a.count, b.count) > 2 && Phrase.distance(a, b) <= 1) }
        guard a == b else { return false }
        // "Run" and "ran", or "in" and "on", sound alike too, but that's someone changing their words.
        let small: Set<String> = ["a", "an", "in", "on", "is", "as", "at", "it", "of", "if", "his", "has", "was", "us", "he", "i", "am", "me", "my"]
        func root(_ w: String) -> String { let t = NLTagger(tagSchemes: [.lemma]); t.string = w; t.setLanguage(.english, range: w.startIndex..<w.endIndex); return t.tag(at: w.startIndex, unit: .word, scheme: .lemma).0?.rawValue ?? w }
        return from.count != to.count || !zip(from, to).contains { $0 != $1 && (small.contains($0) || small.contains($1) || root($0) == root($1)) }
    }

    /// iPhone, GitHub, NASA: capitals that are part of the word.
    private static func isMixed(_ s: String) -> Bool { s.dropFirst().contains(where: \.isUppercase) }
    private static func small(_ s: String) -> String {
        let first = String(s.prefix { !$0.isWhitespace }), plain = first.replacingOccurrences(of: "’", with: "'")
        guard !isMixed(first), plain != "I", !plain.hasPrefix("I'"), !Rules.isName(first) else { return s }
        return s.prefix(1).lowercased() + s.dropFirst()
    }

    /// Adds one. A newer one wins over what was there before.
    static func add(_ new: KnownPhrase, to all: inout [KnownPhrase]) {
        func same(_ x: String, _ y: String) -> Bool { x.lowercased() == y.lowercased() }
        all.removeAll { same($0.heard, new.heard) || (same($0.heard, new.meant) && same($0.meant, new.heard)) }
        all.append(new)
    }

    static func fix(_ text: String, _ all: [KnownPhrase]) -> String {
        var s = text
        // The longest first, since it knows the most.
        for one in all.sorted(by: { $0.heard.count > $1.heard.count }) {
            let words = one.heard.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)).replacingOccurrences(of: "['’]", with: "['’]", options: .regularExpression) }
            guard !words.isEmpty, !one.meant.isEmpty, let regex = try? NSRegularExpression(pattern: #"(?<![\w@/])"# + words.joined(separator: #",?\s+"#) + #"(?![\w@]|['’]\w)"#, options: .caseInsensitive) else { continue }
            let meant = one.meant as NSString, inside = meant.range(of: one.heard, options: .caseInsensitive).location
            for hit in regex.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
                let whole = s as NSString
                // It's already right. "Ann" to "Mary Ann" shouldn't make "Mary Mary Ann".
                if inside != NSNotFound {
                    let from = hit.range.location - inside
                    if from >= 0, from + meant.length <= whole.length, whole.substring(with: NSRange(location: from, length: meant.length)).lowercased() == one.meant.lowercased() { continue }
                }
                var put = one.meant
                let first = String(put.prefix { !$0.isWhitespace })
                if !isMixed(first), Phrase.matches(#"(?:^|[.?!\n]["”’)]?)\s*$"#, whole.substring(to: hit.range.location)), whole.substring(with: hit.range).first?.isUppercase == true { put = put.prefix(1).uppercased() + put.dropFirst() }
                s = whole.replacingCharacters(in: hit.range, with: put)
            }
        }
        return s
    }
}
