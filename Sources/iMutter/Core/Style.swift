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
    /// Short forms to use, like "bc" for "because".
    var short: [String: String]?
    var tone: Tone?
    /// Emails are neat unless the person picked something else.
    var feel: Tone { tone ?? (name == "Email" ? .neat : .mine) }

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

    /// Common short forms, for picking from.
    static let shorthandGroups: [(name: String, forms: [(String, String)])] = [
        ("Everyday", [("because", "bc"), ("you", "u"), ("your", "ur"), ("are", "r"), ("though", "tho"), ("okay", "ok"), ("please", "pls"), ("thanks", "thx"), ("thank you", "ty"), ("thank you so much", "tysm"), ("you’re welcome", "yw"), ("no problem", "np"), ("no worries", "nw"), ("sorry", "sry"), ("probably", "prob"), ("definitely", "def"), ("obviously", "obv"), ("seriously", "srsly"), ("really", "rly"), ("about", "abt"), ("before", "b4"), ("without", "w/o"), ("with", "w/"), ("people", "ppl"), ("something", "smth"), ("someone", "smn"), ("nothing", "nth"), ("favorite", "fav"), ("message", "msg"), ("picture", "pic"), ("information", "info"), ("homework", "hw"), ("birthday", "bday"), ("boyfriend", "bf"), ("girlfriend", "gf"), ("best friend", "bff"), ("love", "luv"), ("great", "gr8"), ("of course", "ofc")]),
        ("Reactions", [("laughing out loud", "lol"), ("laughing my a** off", "lmao"), ("laughing my f***ing a** off", "lmfao"), ("rolling on the floor laughing", "rofl"), ("oh my god", "omg"), ("oh my gosh", "omg"), ("shaking my head", "smh"), ("what the f***", "wtf"), ("what the actual f***", "wtaf"), ("what the hell", "wth"), ("what the heck", "wth"), ("as f***", "af"), ("shut the f*** up", "stfu"), ("for f***’s sake", "ffs"), ("I swear to god", "istg"), ("on god", "ong"), ("for real", "fr"), ("just kidding", "jk"), ("too much information", "tmi"), ("greatest of all time", "goat"), ("for the win", "ftw"), ("fear of missing out", "fomo"), ("you only live once", "yolo"), ("if you know you know", "iykyk")]),
        ("What I think", [("I don’t know", "idk"), ("I don’t care", "idc"), ("I don’t f***ing care", "idfc"), ("I guess", "ig"), ("to be honest", "tbh"), ("to be fair", "tbf"), ("not gonna lie", "ngl"), ("in my opinion", "imo"), ("in my humble opinion", "imho"), ("whatever", "wtv"), ("never mind", "nvm"), ("no big deal", "nbd"), ("my bad", "mb"), ("you know", "yk"), ("you know what I mean", "ykwim"), ("if you know what I mean", "iykwim"), ("if I remember correctly", "iirc"), ("correct me if I’m wrong", "cmiiw"), ("as far as I know", "afaik")]),
        ("Asking", [("what are you doing", "wyd"), ("where are you at", "wya"), ("how are you", "hru"), ("how about you", "hbu"), ("what about you", "wbu"), ("what do you mean", "wdym"), ("what do you think", "wdyt"), ("what’s up", "sup"), ("let me know", "lmk"), ("hit me up", "hmu")]),
        ("Hi and bye", [("good morning", "gm"), ("good night", "gn"), ("happy birthday", "hbd"), ("have a great day", "hagd"), ("be right back", "brb"), ("on my way", "omw"), ("on the way", "otw"), ("got to go", "gtg"), ("talk to you later", "ttyl"), ("talk to you soon", "ttys"), ("see you", "cya"), ("see you later", "cya"), ("good game", "gg"), ("I love you", "ily"), ("I love you so much", "ilysm"), ("I miss you", "imy")]),
        ("Time", [("right now", "rn"), ("tomorrow", "tmrw"), ("tonight", "tn"), ("today", "tdy"), ("weekend", "wknd"), ("minutes", "mins"), ("hours", "hrs"), ("real quick", "rq"), ("at the moment", "atm"), ("as soon as possible", "asap"), ("estimated time of arrival", "eta"), ("to be determined", "tbd"), ("to be announced", "tba")]),
        ("Slang spellings", [("going to", "gonna"), ("want to", "wanna"), ("got to", "gotta"), ("kind of", "kinda"), ("sort of", "sorta"), ("out of", "outta"), ("let me", "lemme"), ("give me", "gimme"), ("don’t know", "dunno"), ("come on", "cmon"), ("about to", "bouta"), ("you all", "yall")]),
        ("Online", [("by the way", "btw"), ("for your information", "fyi"), ("in real life", "irl"), ("direct message", "dm"), ("do not disturb", "dnd"), ("away from keyboard", "afk"), ("in case you missed it", "icymi"), ("too long didn’t read", "tldr"), ("throwback Thursday", "tbt")]),
    ]
    static let shorthand = shorthandGroups.flatMap(\.forms)

    /// Matches the words however they were said or written.
    static func pattern(_ phrase: String) -> String {
        if phrase == "what the f***" { return #"\bwhat the f(?:uck\b|\*+(?!\w)|---|\b(?![*\w-]))"# }
        // Swears can come out spelled or starred.
        func one(_ word: String) -> String {
            switch word {
            case "f***": return #"f(?:uck|\*+|---)(?!\w)"#
            case "f***ing": return #"f(?:ucking|uckin|\*+ing|\*+|---ing)(?!\w)"#
            case "f***’s": return #"f(?:uck|\*+|---)['’]?s\b"#
            case "a**": return #"a(?:ss|\*+)(?!\w)"#
            default: return NSRegularExpression.escapedPattern(for: word).replacingOccurrences(of: "’", with: "['’]?").replacingOccurrences(of: "'", with: "['’]?").replacingOccurrences(of: "gonna", with: "(?:gonna|going to)")
            }
        }
        var p = phrase.split(separator: " ").map { one(String($0)) }.joined(separator: #",?\s+"#)
        // "Going to the store" is a place, not "gonna". Only a verb can follow.
        if phrase == "going to" { p += #"(?=\s+(?!the\b|a\b|an\b|my\b|your\b|his\b|her\b|our\b|their\b|this\b|that\b|school\b|work\b|bed\b|church\b|(?-i:[A-Z]))\w)"# }
        if phrase == "want to" { p = #"(?<!you )"# + p }
        // "What kind of music" isn't "what kinda music". Neither is "a kind of cheese".
        if ["kind of", "sort of"].contains(phrase) { p = #"(?<!what )(?<!which )(?<!this )(?<!that )(?<!any )(?<!some )(?<!a )(?<!the )"# + p }
        // "Out of" and "about to" mean the same everywhere, but "you all" doesn't in "love you all the time".
        if phrase == "you all" { p += #"(?! (?:the|of|day|night|this|that)\b)"# }
        if phrase == "love" { p = #"(?<!in )"# + p }
        return #"\b"# + p + #"(?!\w)(?!['’]\w)"#
    }

    static let friends = WritingStyle(name: "Texting", example: lowercase)
    static let email = WritingStyle(name: "Email", example: phrase)
    static let work = WritingStyle(name: "Everything else", example: phrase)

    /// Compares what was typed with how the person fixed it, and changes the style to match.
    /// Returns what was learned, in words. Only looks and short forms count; real edits are left alone.
    mutating func learn(from old: String, to new: String) -> [String] {
        var said: [String] = []
        func flat(_ s: String) -> [String] { Phrase.words(s).map { Phrase.bare($0) } }
        let place = name == "Texting" ? "when texting" : name == "Email" ? "in emails" : "here"
        if flat(old) == flat(new), old != new {
            let a = old.replacingOccurrences(of: "’", with: "'"), b = new.replacingOccurrences(of: "’", with: "'")
            let endsA = a.last.map { ".!?".contains($0) } == true, endsB = b.last.map { ".!?".contains($0) } == true
            if a.hasSuffix("."), !endsB, lastPeriod { example = String(example.reversed().drop { ".!? ".contains($0) }.reversed()); said.append("no last period " + place) }
            if !endsA, b.hasSuffix("."), !lastPeriod { example += "."; said.append("a last period " + place) }
            if let x = a.first, let y = b.first, x.lowercased() == y.lowercased(), x != y, !a.hasPrefix("I "), !a.hasPrefix("I'") {
                if y.isLowercase, capitals { example = Phrase.replace(#"(^|[.!?]\s+)(\p{L})"#, in: example) { $0[2] == "I" ? $0[0] : $0[1] + $0[2].lowercased() }; said.append("lowercase starts " + place) }
                if y.isUppercase, !capitals { example = Phrase.replace(#"(^|[.!?]\s+)(\p{L})"#, in: example) { $0[1] + $0[2].uppercased() }; said.append("capitals at the start " + place) }
            }
            func count(_ s: String, _ c: Character) -> Int { s.filter { $0 == c }.count }
            if count(a, "'") > 0, count(b, "'") == 0, apostrophes { example = example.filter { !"'’".contains($0) }; said.append("no apostrophes " + place) }
            if count(a, "'") == 0, count(b, "'") > 0, !apostrophes { for (x, y) in [("im", "i’m"), ("dont", "don’t"), ("sams", "sam’s")] { example = Phrase.replace(#"\b"# + x + #"\b"#, in: example) { p in p[0].first!.isUppercase ? y.prefix(1).uppercased() + y.dropFirst() : y } }; said.append("apostrophes " + place) }
            if count(a, ",") > 0, count(b, ",") == 0, commas { example = example.replacingOccurrences(of: ",", with: ""); said.append("no commas " + place) }
            if count(a, ",") == 0, count(b, ",") > 0, !commas { example = Phrase.replace(#"\blate so\b"#, in: example) { p in p[0].prefix(4) + ", so" }; if commas { said.append("commas " + place) } }
            if Phrase.words(a).contains("I") || a.contains("I'"), !b.contains("I"), capitalI { example = Phrase.replace(#"\bI\b"#, in: example) { _ in "i" }; said.append("a small i " + place) }
            if Phrase.matches(#"\bi\b"#, b), a.range(of: #"\bi\b"#, options: .regularExpression) != nil, b.range(of: #"\bI\b"#, options: .regularExpression) != nil, !capitalI { example = Phrase.replace(#"\bi(?=\b|['’])"#, in: example) { _ in "I" }; example = example.replacingOccurrences(of: #"\bim\b"#, with: "Im", options: .regularExpression); said.append("a capital I " + place) }
            return said
        }
        // One stretch of words was swapped. If one side is a short form of the other, keep it.
        let a = Phrase.words(old).map(String.init), b = Phrase.words(new).map(String.init)
        let head = zip(a, b).prefix { Phrase.bare($0) == Phrase.bare($1) }.count, tail = zip(a.reversed(), b.reversed()).prefix { Phrase.bare($0) == Phrase.bare($1) }.count
        guard head + min(tail, min(a.count, b.count) - head) < max(a.count, b.count) else { return [] }
        let end = min(tail, min(a.count, b.count) - head), trim = CharacterSet.punctuationCharacters
        let was = a[head..<(a.count - end)].joined(separator: " ").trimmingCharacters(in: trim), now = b[head..<(b.count - end)].joined(separator: " ").trimmingCharacters(in: trim)
        guard !was.isEmpty, !now.isEmpty else { return [] }
        func same(_ x: String, _ y: String) -> Bool { Phrase.bare(x) == Phrase.bare(y) }
        var list = short ?? [:]
        if let (long, _) = Self.shorthand.first(where: { Phrase.matches("^" + Self.pattern($0.0) + "$", was) || same($0.0, was) }), now.count < was.count, !now.contains(" "), Self.looksShort(now, for: long) {
            list[long] = now.lowercased()
            short = list
            return ["“\(now.lowercased())” for “\(long)” " + place]
        }
        if let (long, _) = list.first(where: { same($0.value, was) && (same($0.key, now) || Phrase.matches("^" + Self.pattern($0.key) + "$", now)) }), now.count > was.count, same(long, now) || Phrase.matches("^" + Self.pattern(long) + "$", now) {
            list[long] = nil
            short = list
            return ["“\(long)” spelled out " + place]
        }
        return []
    }

    /// "bc", "cuz" and "idk" are short for something; "Friday" isn't short for "tomorrow".
    static func looksShort(_ short: String, for long: String) -> Bool {
        let s = Phrase.bare(short), l = Phrase.bare(long), initials = Phrase.words(long).compactMap { Phrase.bare($0).first }
        if shorthand.contains(where: { $0.0 == long && $0.1 == s }) || s == String(initials) { return true }
        if ["because": ["cuz", "cause", "coz", "cus", "bcuz"], "okay": ["k", "kk"], "thanks": ["ty", "tysm"], "probably": ["prolly"], "tomorrow": ["tmr", "tmmrw", "tmw"], "you": ["ya"], "whatever": ["wtvr", "whatev"]][long]?.contains(s) == true { return true }
        // Every letter appears in order in the long version.
        var rest = l[...]
        for c in s { guard let i = rest.firstIndex(of: c) else { return false }; rest = rest[rest.index(after: i)...] }
        return s.first == l.first && s.count <= max(3, l.count - 2)
    }

    /// Applies the style. Only looks change, plus any words the person swapped themselves.
    func apply(_ text: String, keeping known: Set<String>, isFinal: Bool) -> String {
        var s = Phrase.replace(#"\b(\d{1,2})(?::(\d\d))? ?([ap])\.?m\b(\.(?=\s+[a-z]|\s*$))?"#, in: text) { p in
            let end = !p[4].isEmpty && self.clock != .dots && p[0].hasSuffix(".") && text.hasSuffix(p[0]) ? "." : ""
            return Self.time(p[1], p[2], pm: p[3].lowercased() == "p", clock) + end
        }
        for (from, to) in (short ?? [:]).sorted(by: { $0.key.count > $1.key.count }) where !to.isEmpty {
            s = Phrase.replace(Self.pattern(from), in: s) { p in
                // Abbreviations like "omg" stay small in the middle, and at the start when that's the style.
                p[0].first!.isUppercase && capitals && !(p[0] == "I" || p[0].hasPrefix("I ") || p[0].hasPrefix("I’") || p[0].hasPrefix("I'")) ? to.prefix(1).uppercased() + to.dropFirst() : to
            }
        }
        for (from, to) in swaps where short?[from] == nil { s = Phrase.replace(#"\b"# + from + #"\b(?!['’])"#, in: s) { p in p[0].first!.isUppercase && capitals ? to.prefix(1).uppercased() + to.dropFirst() : to } }
        if !capitals {
            s = Phrase.replace(#"(^"?|[.!?]"?\s+"?|, "|\n(?:- |\d+\. )?"?)(\p{L})([\p{L}'’]*)"#, in: s) { p in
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
        if !questionMarks { s = Phrase.replace(#"\?("?(?:\s|$))"#, in: s) { p in p[1] } }
        if !periods { s = Phrase.replace(#"(\p{L}{2,})\.("?\s+)(?=\S)"#, in: s) { p in p[1] + p[2] } }
        if isFinal, !lastPeriod, s.hasSuffix("."), !s.hasSuffix(".."), !s.hasSuffix(".m.") { s.removeLast() }
        if isFinal, !lastPeriod, s.hasSuffix(".\""), !s.hasSuffix("..\"") { s = s.dropLast(2) + "\"" }
        return s
    }
}
