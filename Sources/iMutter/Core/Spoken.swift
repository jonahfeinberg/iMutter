import Foundation

/// Words that are sometimes orders and sometimes just words: "period", "next sentence", "press enter".
enum Spoken {
    /// Right before one of these, it's about the thing itself: "the next sentence", "a new paragraph".
    static let about = #"(?<!\b(?:a|an|the|that|this|my|your|his|her|their|our|its|no|any|every|each|another|one|two|three|first|second|last|whole|entire|of|with|without|word|words|say|said|says|saying|write|wrote|read|add|adding|need|needs|start|starts|started|starting|begin|make|insert|want|called)[ ,])"#
    /// Kinds of period that aren't a dot.
    private static let kinds = #"\b(?:time|trial|grace|waiting|test|class|free|lunch|study|notice|payment|pay|holiday|rest|cooling|cooling off|incubation|probation|transition|recovery|long|short|brief|same|later|early|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|last|next|final|jurassic|triassic|victorian|colonial|romantic|classical|history|math|science|english|gym|art|a|an|the|that|this|my|your|his|her|their|our|its|no|any|every|each|per|of|on|word|said|say|missed)[ -]period\b"#
    private static let more = #"(?!['’s-])(?!,? (?:of|piece|pieces|drama|dramas|cramps|pains?|pain|products?|costume|costumes|instrument|instruments|furniture|when|where|during|between|from|for|ended|ends|started|starts|lasted|lasts|is|was|will|has|had|key|button|sign|symbol)\b)"#

    /// Whether this "period" can only be told from what the sentence means.
    static func isUnclear(_ s: String) -> Bool { Phrase.matches(#"\w \bperiod\b"# + more, Phrase.replace(kinds, in: s) { _ in "" }) }

    /// "I went home next sentence it was late" becomes two sentences.
    static func ends(_ text: String) -> String {
        guard Phrase.matches(#"\b(sentence|period)\b"#, text) else { return text }
        let next = #"([^\s,.?!])?([\s,.?!]*)"# + about + #"\b(?:next|new) sentence\b(?!['’-])(?!,? (?:is|are|was|were|must|should|(?:will|would|could|can)(?! (?:you|we|i|he|she|they)\b)|in|of|on|about|says|said|has|had|needs|need|starts|started|that|which|to|for|or|after|before|because|sounds|doesn['’]t|makes|made|please)\b)[,.?!]*(\s*)(\p{L}?)"#
        var s = Phrase.replace(next, in: text) { p in
            if p[1].isEmpty, p[4].isEmpty { return nil }
            let mark = p[2].last { ".?!".contains($0) } ?? p[2].first { ".?!".contains($0) } ?? "."
            return (p[1].isEmpty ? "" : p[1] + String(mark)) + (p[4].isEmpty ? "" : (p[1].isEmpty ? "" : " ") + p[4].uppercased())
        }
        // The speech model already heard a new sentence there, or there's nothing after it.
        guard let regex = try? NSRegularExpression(pattern: #"([\p{L}\d'’]) [Pp]eriod\b"# + more + #"[.,]?(?=\s+\p{Lu}|\s*$)"#) else { return s }
        let hits = regex.matches(in: s, range: NSRange(s.startIndex..., in: s))
        for hit in hits.reversed() {
            guard let all = Range(hit.range, in: s), let end = Range(hit.range(at: 1), in: s) else { continue }
            // "First period" in the same breath doesn't change what the others mean.
            if Phrase.matches(kinds + "$", String(s[..<all.upperBound]).trimmingCharacters(in: .punctuationCharacters)) { continue }
            // "It was a strange period" has something for it to belong to.
            let before = Phrase.words(String(s[..<end.upperBound])).suffix(3).dropLast().map(Phrase.bare)
            guard !before.contains(where: { ["a", "an", "the", "this", "that", "my", "your", "his", "her", "their", "our", "its", "every", "each", "one"].contains($0) }) else { continue }
            s.replaceSubrange(all, with: String(s[end]) + ".")
        }
        return s
    }

    /// The words before a closing "press enter", or nil if it isn't an order. A sent message can't be taken back, so this has to be clear.
    static func beforeEnter(_ words: String, sendIt: Bool, pressEnter: Bool) -> String? {
        if let kept = maybeEnter(words, sendIt: sendIt, pressEnter: pressEnter), kept.isSure { return kept.before }
        guard pressEnter, let hit = words.range(of: #"(?:^|[\s,]+)(?:(?:and|then|now|okay|ok) )*(?:press|hit) (?:enter|return)\W*$"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let order = words[hit], before = words[..<hit.lowerBound]
        if before.isEmpty { return "" }
        let ended = before.last.map { ".?!".contains($0) } ?? false
        let sentence = before.range(of: #"[.?!]\s+(?=[^.?!]*$)"#, options: .regularExpression).map { before[$0.upperBound...] } ?? before[...]
        if !ended {
            // "Then press enter" and "you just press enter" explain something.
            if Phrase.matches(#"\b(and|then)\b"#, String(order)) { return nil }
            if Phrase.matches(#"\b(to|you|i|we|they|he|she|just|or|must|can|can['’]t|will|should|could|would|not|don['’]t|didn['’]t|never|always|when|if|after|before|by|button|says?|said|word|words|and|then|please|simply|also|finally)$"#, String(before)) { return nil }
            if Phrase.matches(#"^\W*((and|so|then|okay|ok) )?(to|if|when|once|after|before|type|click|open|enter|select|choose|fill|first|next|finally)\b"#, String(sentence)) { return nil }
        } else if Phrase.matches(#"\b(and|then)\b"#, String(order)), Phrase.matches(#"\b(type|click|select|choose|fill in|open|password|field|box)\b"#, String(before)) { return nil }
        return cut(before)
    }

    private static func cut(_ s: Substring) -> String {
        var s = String(s)
        while let c = s.last, c.isWhitespace || c == "," { s.removeLast() }
        if let last = s.last, last.isLetter || last.isNumber { s += "." }
        return s
    }

    /// The words before a closing "enter" or "send it", and whether that's clearly an order. Nil when it clearly isn't.
    static func maybeEnter(_ words: String, sendIt: Bool, pressEnter: Bool) -> (before: String, isSure: Bool)? {
        let ways = (pressEnter ? ["enter"] : []) + (sendIt ? ["send it", "send this", "send that", "send", "send (?:the|this|my) message", "(?:press|hit|click) send"] : [])
        guard !ways.isEmpty, let hit = words.range(of: #"(?:^|[\s,]+)(?:(?:now|okay|ok) )?(?:"# + ways.joined(separator: "|") + #")\W*$"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let before = words[..<hit.lowerBound], order = words[hit]
        // Said on its own, it was looked at as a whole before.
        if before.isEmpty { return nil }
        if order.contains("?") { return nil }
        if Phrase.matches(#"\b(to|you|i|we|they|he|she|it|please|and|then|or|will|just|don['’]t|didn['’]t|not|never|could|should|would|can|can['’]t|must|let['’]s|gonna|wanna|who|when|if|before|after|the|a|an|my|your|says?|said|word|press|hit|click|re|do|did|does|may|cannot|center|also|control|shift|command)[,]?$"#, String(before)) { return nil }
        let ended = before.last.map { ".?!".contains($0) } ?? false
        if !Phrase.matches(#"^\W*enter\W*$"#, String(order)) || !ended {
            // "When it's done, send it" and "The essay is ready. Send it" are about sending something else. Not sending by mistake matters most.
            let last = Composer.sentences(String(before)).last ?? String(before)
            if Phrase.matches(#"^\W*(?:(?:and|so|then|okay|ok) )?(?:when|if|once|after|as soon as|before|until|whenever)\b"#, last), !last.hasSuffix("?") { return nil }
            if Phrase.matches(#"\b(?:essay|draft|report|letter|email|e-mail|slides|paper|file|package|photo|picture|video|resume|application|form|invoice|document|invitation|box)\b[^?]*\b(?:is|are|looks?|reads?|sounds?|seems?|was)\b[^?]*$"#, last) { return nil }
        }
        // "See you at six. Enter." can't be anything else.
        return (cut(before), ended && Phrase.matches(#"^\W*enter\W*$"#, String(order)))
    }

    /// "Hi Sam, … Thanks, Maya" the way a letter looks.
    static func letter(_ text: String) -> String {
        var s = text
        let name = #"(?-i:\p{Lu})[\p{L}'’-]*\.?(?: (?:and |& )?(?-i:\p{Lu})[\p{L}'’-]*){0,2}"#
        s = Phrase.replace(#"^((?:hi|hey|hello|dear|good (?:morning|afternoon|evening)),? (?:"# + name + #"|everyone|all|team|there|folks|guys))[,.!]\s+(\S)"#, in: s) { $0[1] + ",\n\n" + $0[2].uppercased() }
        s = Phrase.replace(#"([.?!])\s+((?:thanks|thank you|thanks so much|thank you so much|many thanks|best|best regards|kind regards|regards|warmly|sincerely|cheers|love|talk soon|see you soon)),?\s+("# + name + #")[.!]?\s*$"#, in: s) { $0[1] + "\n\n" + $0[2].prefix(1).uppercased() + $0[2].dropFirst() + ",\n" + ($0[3].hasSuffix(".") ? String($0[3].dropLast()) : $0[3]) }
        return s
    }
}
