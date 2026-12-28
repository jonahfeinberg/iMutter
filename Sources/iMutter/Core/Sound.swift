import AppKit

/// A word on the screen that sounds like something that was just said.
struct Maybe: Hashable, Sendable {
    let heard: String
    let word: String
}

/// Finds names, addresses and code words that sound like what was heard, however they are spelled.
@MainActor
final class SoundMatcher {
    private struct Term { let word: String; let code: [Character]; let weight: Double; let parts: Int; let isAddress: Bool; let isSplit: Bool }
    private struct Hit { let word: String; let score: Double; let isSure: Bool; var isCode = false }
    private let terms: [Term]
    private var seen: [String: Hit?] = [:]

    init(_ words: [String]) {
        var used = Set<String>()
        terms = words.filter { used.insert($0).inserted }.compactMap { word in
            let parts = Self.spoken(word), code = Self.code(parts), weight = Self.weight(code)
            guard weight >= 2 else { return nil }
            return Term(word: word, code: code, weight: weight, parts: parts.count, isAddress: word.contains(".") || word.contains("@"), isSplit: parts.count > 1)
        }
    }

    /// The words with every sure match spelled right.
    func fixed(_ text: String) -> String { matches(text).filter(\.hit.isSure).reversed().reduce(into: text) { $0.replaceSubrange($1.range, with: $1.hit.word) } }

    /// Matches only the sentence can settle, for the language model.
    func maybes(_ text: String) -> [Maybe] {
        var out: [Maybe] = []
        for m in matches(text) where !m.hit.isSure {
            let one = Maybe(heard: String(text[m.range]), word: m.hit.word)
            if !out.contains(one) { out.append(one) }
        }
        return Array(out.prefix(6))
    }

    private func matches(_ text: String) -> [(range: Range<String.Index>, hit: Hit)] {
        guard !terms.isEmpty else { return [] }
        let words = Phrase.words(text)
        var found: [(from: Int, to: Int, range: Range<String.Index>, hit: Hit)] = []
        for i in words.indices {
            for n in 1...7 where i + n <= words.count {
                // Names don't run from one sentence into the next, but "Mr. Feinberg" does.
                if n > 1, let end = words[i + n - 2].last, ".!?,;:".contains(end), !["mr.", "mrs.", "ms.", "dr.", "st."].contains(words[i + n - 2].lowercased()) { break }
                let range = Self.trimmed(words[i].startIndex..<words[i + n - 1].endIndex, in: text)
                guard !range.isEmpty else { continue }
                let heard = String(text[range])
                let hit: Hit?
                if let known = seen[heard] { hit = known } else { hit = best(heard, words: n); seen[heard] = .some(hit) }
                // Nobody is called "a coffee".
                if let hit, !hit.isSure, n == 1, heard.first!.isLowercase, i > 0, ["a", "an", "the", "some", "more", "my", "your", "this", "any", "no", "of"].contains(words[i - 1].lowercased()), !hit.isCode, hit.word.first!.isUppercase { continue }
                if let hit, hit.isSure || !hit.isCode || Self.isAboutCode(text, range) { found.append((i, i + n, range, hit)) }
            }
        }
        // The closest match wins wherever two overlap.
        var kept: [(from: Int, to: Int, range: Range<String.Index>, hit: Hit)] = []
        for f in found.sorted(by: { ($0.hit.score, $1.to - $1.from) < ($1.hit.score, $0.to - $0.from) }) where !kept.contains(where: { $0.from < f.to && f.from < $0.to }) { kept.append(f) }
        return kept.sorted { $0.from < $1.from }.filter { $0.hit.word != String(text[$0.range]) }.map { ($0.range, $0.hit) }
    }

    /// "Get user data" can be something to do, or the name of a function. The words around it tell.
    private static func isAboutCode(_ s: String, _ r: Range<String.Index>) -> Bool {
        let thing = "function|method|variable|class|struct|enum|property|field|constant|file|module|component|view|type|parameter|argument|hook|script|column|key|package|app|site|page|website|link"
        return Phrase.matches(#"\b(the|a|an|open|call|calls|calling|run|running|rename|renamed|use|uses|using|in|inside|from|into|on|named|called|import|edit|check|on to|"# + thing + #")\s+$"#, String(s[..<r.lowerBound])) || Phrase.matches(#"^\s+("# + thing + #")\b"#, String(s[r.upperBound...]))
    }

    /// Without the punctuation around it, and without 's.
    private static func trimmed(_ r: Range<String.Index>, in s: String) -> Range<String.Index> {
        var from = r.lowerBound, to = r.upperBound
        while from < to, !s[from].isLetter, !s[from].isNumber, !"@#".contains(s[from]) { from = s.index(after: from) }
        while from < to, !s[s.index(before: to)].isLetter, !s[s.index(before: to)].isNumber { to = s.index(before: to) }
        for end in ["'s", "’s"] where s[from..<to].hasSuffix(end) { to = s.index(to, offsetBy: -2) }
        return from..<to
    }

    private func best(_ heard: String, words: Int) -> Hit? {
        let parts = Self.spoken(heard), code = Self.code(parts), weight = Self.weight(code)
        guard weight >= 1.5, let first = code.first else { return nil }
        var top: (term: Term, score: Double)?
        for t in terms where words <= t.parts + 2 && abs(t.weight - weight) <= 0.35 * max(t.weight, weight) {
            // Names are rarely misheard right at the start.
            if let begin = t.code.first, first != "h", begin != "h", !Self.isVowel(first) || !Self.isVowel(begin), Self.cost(first, begin) > 0.5 { continue }
            let score = Self.distance(code, t.code) / max(t.weight, weight)
            if score < top?.score ?? 0.31 || (score == top?.score && t.word.lowercased() == heard.lowercased()) { top = (t, score) }
        }
        guard let top else { return nil }
        if heard == top.term.word { return Hit(word: heard, score: -1, isSure: true) }
        let plain = Phrase.words(heard).map { $0.trimmingCharacters(in: .punctuationCharacters) }
        if top.term.isAddress {
            let saysIt = heard.contains("@") || Phrase.matches(#"\bdot\b|\w\.\w"#, heard)
            return top.score <= (saysIt ? 0.16 : 0.05) ? Hit(word: top.term.word, score: top.score, isSure: saysIt && top.score <= 0.13) : nil
        }
        // An ordinary word has to sound almost exactly like it. A name or a word that isn't one has more room.
        let isStrange = plain.contains { Rules.isUnknown($0) }, isNamed = !isStrange && words == 1 && heard.first!.isUppercase && Rules.isName(heard)
        guard top.score <= (isStrange ? 0.3 : isNamed ? 0.14 : 0.17) else { return nil }
        let isSure = words == 1 && !top.term.isSplit && (isStrange && top.score <= 0.2 || isNamed && top.score <= 0.07) || heard.lowercased() == top.term.word.lowercased() && Rules.isUnknown(heard)
        return Hit(word: top.term.word, score: top.score, isSure: isSure, isCode: !isStrange && top.term.isSplit && top.term.word.range(of: #"_|^[a-z]{2,}[A-Z]"#, options: .regularExpression) != nil && words > 1 && plain.allSatisfy { !Rules.isProper($0) })
    }

    // MARK: How words sound

    /// Names whose spelling says little about their sound.
    private static let odd: [String: String] = [
        "siobhan": "shivon", "niamh": "neev", "saoirse": "sersha", "caoimhe": "keeva", "aoife": "eefa", "sean": "shon", "sinead": "shinaid", "eoin": "owen", "nguyen": "win", "xochitl": "sochil", "joaquin": "wakeen",
        "jose": "hosay", "jorge": "horhay", "juan": "wan", "javier": "havier", "jesus": "haysus", "julio": "hulio", "guillermo": "giyermo", "geoff": "jef", "geoffrey": "jefree", "stephen": "steven", "phoebe": "feebee", "chloe": "kloee", "zoe": "zoee",
        "hermione": "hermioni", "penelope": "penelopi", "persephone": "persefoni", "isla": "ila", "louis": "luee", "leigh": "lee", "leicester": "lester", "worcester": "wooster", "xiao": "shao", "xavier": "zavier", "zhang": "jang", "zhou": "jo", "qi": "chee", "xi": "shee", "cheng": "chung",
        "thomas": "tomas", "theresa": "teresa", "anthony": "antony", "hugh": "hyu", "sioux": "soo", "yosemite": "yosemiti", "colonel": "kernel", "one": "wun", "two": "too", "eight": "ate", "you": "yu", "eye": "i", "why": "y", "are": "r", "see": "c", "sea": "c", "bee": "b", "tea": "t", "queue": "q", "kaitlin": "katelin", "caitlin": "katelin", "caitlyn": "katelin",
    ]
    private static let letters: [Character: String] = ["a": "e", "b": "bi", "c": "si", "d": "di", "e": "i", "f": "ef", "g": "ji", "h": "ech", "i": "a", "j": "je", "k": "ke", "l": "el", "m": "em", "n": "en", "o": "o", "p": "pi", "q": "kyu", "r": "ar", "s": "es", "t": "ti", "u": "yu", "v": "vi", "w": "dabelyu", "x": "eks", "y": "wa", "z": "zi"]

    /// "mrfeinberg.com" as mr, feinberg, dot, com. Works for what's on screen and for what was heard.
    static func spoken(_ s: String) -> [String] {
        var out = "", last: Character = " "
        for (i, c) in s.enumerated() {
            if c.isUppercase, last.isLowercase || last.isNumber { out += " " }
            if c.isNumber != last.isNumber, last.isLetter || c.isLetter, last != " " { out += " " }
            if c == "@" { out += i == 0 ? " " : " at " } else if c == "." { out += " dot " } else if c.isLetter || c.isNumber { out.append(c) } else if c != "'", c != "’" { out += " " }
            last = c
        }
        var words = out.lowercased().split(separator: " ").map(String.init)
        // The dot in "Mr." isn't part of an address.
        if words.last == "dot" { words.removeLast() }
        for i in words.indices.reversed() where words[i] == "dot" && i > 0 && ["mr", "mrs", "ms", "dr", "st"].contains(words[i - 1]) { words.remove(at: i) }
        return words.compactMap { ["mister": "mr", "missus": "mrs", "doctor": "dr", "underscore": nil, "dash": nil, "hyphen": nil, "slash": nil, "hashtag": nil][$0] ?? $0 }
    }

    static func code(_ words: [String]) -> [Character] {
        var out: [Character] = []
        for word in words {
            // "mr" at the front of an address was said as "mister".
            for piece in word == "mr" ? ["mister"] : word == "dr" ? ["doctor"] : word.count > 5 && word.hasPrefix("mr") ? ["mister", String(word.dropFirst(2))] : word.count > 5 && word.hasPrefix("dr") && !"aeiouy".contains(word.dropFirst(2).first!) ? ["doctor", String(word.dropFirst(2))] : [word] {
                for c in word.count == 1 && word != "a" ? letters[word.first!].map(Array.init) ?? Array(word) : code(odd[piece] ?? piece) where out.last != c { out.append(c) }
            }
        }
        return out
    }

    /// A rough spelling of one word's sound. Capitals stand for sh, ch and th.
    private static func code(_ word: String) -> [Character] {
        var s = word.folding(options: .diacriticInsensitive, locale: nil)
        if s.count == 1 { return letters[s.first!].map(Array.init) ?? Array(s) }
        for (a, b) in [("^kn", "n"), ("^wr", "r"), ("^ps", "s"), ("^x", "z"), ("mb$", "m"), ("mn$", "m"), ("tch", "C"), ("sch", "S"), ("cz", "C"), ("tion", "Sun"), ("sion", "Sun"), ("cia", "Sa"), ("igh", "a"), ("eigh", "e"), ("ough", "o"), ("augh", "o"), ("gh", ""), ("ph", "f"), ("sh", "S"), ("ch", "C"), ("th", "T"), ("ck", "k"), ("wh", "w"), ("qu", "kw"), ("q", "k"), ("dge?", "j"), ("(?<=[aeo])w(?![aeiouy])", ""), ("c(?=[eiy])", "s"), ("c", "k"), ("x", "ks"), ("z", "s"), ("(?<=[aeiouy].|[aeiouy]..)e$", "")] {
            s = s.replacingOccurrences(of: a, with: b, options: .regularExpression)
        }
        var out: [Character] = []
        for c in s {
            // Long and short vowels blur together, so a run of them counts once.
            if "aeiouy".contains(c), let l = out.last, "aeiouy".contains(l) { continue }
            if out.last != c { out.append(c) }
        }
        return out
    }

    private static func isVowel(_ c: Character) -> Bool { "aeiouy".contains(c) }
    private static func weight(_ c: Character) -> Double { isVowel(c) ? 0.4 : c == "h" ? 0.3 : 1 }
    private static func weight(_ code: [Character]) -> Double { code.reduce(0) { $0 + weight($1) } }
    private static let alike: [Set<Character>] = [["b", "p"], ["d", "t"], ["g", "k"], ["v", "f"], ["v", "w"], ["v", "b"], ["s", "S"], ["S", "C"], ["j", "C"], ["k", "C"], ["j", "g"], ["m", "n"], ["T", "t"], ["T", "f"], ["T", "d"], ["l", "r"]]
    private static func cost(_ a: Character, _ b: Character) -> Double {
        if a == b { return 0 }
        if isVowel(a), isVowel(b) { return 0.2 }
        return alike.contains([a, b]) ? 0.45 : 1
    }

    static func distance(_ a: [Character], _ b: [Character]) -> Double {
        var row = b.reduce(into: [0.0]) { $0.append($0.last! + weight($1)) }
        for x in a {
            var last = row[0]
            row[0] += weight(x)
            for j in b.indices {
                let keep = row[j + 1]
                row[j + 1] = min(row[j + 1] + weight(x), row[j] + weight(b[j]), last + cost(x, b[j]))
                last = keep
            }
        }
        return row[b.count]
    }
}
