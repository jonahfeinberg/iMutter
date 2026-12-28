import Foundation

/// "She said quote see you soon end quote" becomes: She said "see you soon."
/// The language model only gets these right most of the time, so they're put in before it sees anything.
enum Quotes {
    /// Before "quote", these mean it's about a quote: "a quote", "can you quote me a price".
    private static let about = #"(?<!\b(?:a|an|the|this|that|my|your|his|her|their|our|its|any|every|each|another|some|no|one|to|can|could|will|would|you|we|they|please|first|second|last|next|favorite|famous|good|great|price|free|direct|word|in|of|with|end|close|closed|un) )"#
    private static let opens = #"\b(?:(?:open|begin|start) quotes?|"# + about + #"quotes?)\b(?!['’-])"#
    private static let closes = #"\b(?:end[ -]?(?:of )?quotes?|un-?quote|closed? quotes?)\b(?!['’-])"#
    private static let options: String.CompareOptions = [.regularExpression, .caseInsensitive]

    /// Someone said "quote" and hasn't said "end quote" yet.
    static func isOpen(_ s: String) -> Bool {
        let text = write(s)
        guard let hit = text.range(of: #"(?:\b(?:open|begin|start) quotes?|"# + about + #"\bquote)\b(?!['’-])(?! (?:me|him|us|them|from|for)\b)"#, options: options) else { return false }
        return Phrase.words(String(text[hit.upperBound...])).count <= 40
    }

    static func write(_ s: String) -> String {
        guard Phrase.matches(closes, s) else { return s }
        var done = "", rest = s
        while let open = rest.range(of: opens, options: options), let close = rest.range(of: closes, options: options, range: open.upperBound..<rest.endIndex) {
            var inside = String(rest[open.upperBound..<close.lowerBound]), before = String(rest[..<open.lowerBound]), after = String(rest[close.upperBound...])
            func trim(_ s: inout String, _ marks: String) { while let c = s.last, marks.contains(c) { s.removeLast() } }
            while let c = inside.first, " ,.:;".contains(c) { inside.removeFirst() }
            trim(&inside, " ,;:")
            // "Quote unquote best friend", and talking about the words themselves.
            if inside.isEmpty || Phrase.matches(#"^(and|or|and then|then)$"#, inside) {
                done += rest[..<close.upperBound]
                rest = after
                continue
            }
            trim(&before, " ")
            // A pause after "she said" can look like the end of a sentence.
            if before.last == ".", Phrase.matches(#"\b(said|says|say|told \w+|asked|wrote|writes|replied|yelled|like|goes|went)\.$"#, before) { before = before.dropLast() + "," }
            let mark = after.prefix { ",.?!".contains($0) }.first
            after = String(after.drop { ",.?!".contains($0) }.drop { $0 == " " })
            let soFar = done + before, isStart = soFar.isEmpty || soFar.last.map { ".?!\n".contains($0) } == true
            if isStart || before.last == "," || before.last == ":" { inside = inside.prefix(1).uppercased() + inside.dropFirst() }
            var end = inside.last.flatMap { ".?!".contains($0) ? $0 : nil }, outside = ""
            let goesOn = !after.isEmpty && (mark == nil || mark == ",") && !(end != nil && mark == nil && after.first!.isUppercase && !Phrase.matches(#"^I\b"#, after))
            if goesOn {
                if end == "." { trim(&inside, "."); end = nil }
                if mark == ",", end == nil { inside += "," }
            } else if let mark, "?!".contains(mark) {
                if end == "." { trim(&inside, "."); end = nil }
                // "Did she say "hello"?" asks about it. "She asked, "Are you okay?"" has the question in it.
                let sentence = Composer.sentences(soFar).last ?? ""
                let asks = !isStart && Phrase.matches(#"^((and|so|but|wait|okay|ok|hey),? )*(who|what|when|where|why|how|which|can|could|would|will|do|does|did|is|are|was|were|has|have|had|should)\b"#, sentence)
                if end == nil { if asks { outside = String(mark) } else { inside.append(mark) } }
            } else if end == nil { inside += "." }
            done += before + (before.isEmpty ? (done.isEmpty || done.last!.isWhitespace ? "" : " ") : before.last!.isNewline ? "" : " ") + "\"" + inside + "\"" + outside + (after.isEmpty ? "" : " ")
            rest = after
        }
        return done + rest
    }

    /// Whether the model kept every quote it was given.
    static func survive(_ answer: String, from said: String) -> Bool {
        func count(_ s: String) -> Int { s.count { "\"“”".contains($0) } }
        return count(answer) >= count(said)
    }

    /// The sentence turned out to go on after the quote.
    static func settle(_ s: String) -> String { s.contains("\"") ? s.replacingOccurrences(of: #"(\p{L})\.(" \p{Ll})"#, with: "$1$2", options: .regularExpression) : s }
}
