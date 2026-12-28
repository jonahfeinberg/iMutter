import Foundation

/// Small sums said out loud: "what's 1 plus 1", then "what was that plus 22".
enum Sum {
    struct Answer: Equatable, Sendable {
        /// The sum, written the way it was understood.
        var asked: String
        var value: Double
        var isMoney = false
        var isPercent = false
        var text: String { !value.isFinite ? "You can’t divide by zero." : isMoney ? (value < 0 ? "−" : "") + "$" + Sum.write(abs(value), money: true) : Sum.write(value) + (isPercent ? "%" : "") }
    }

    // MARK: Numbers in words

    private static let ones = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19].mapValues(Double.init)
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fourty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90].mapValues(Double.init)
    private static let scales = ["hundred": 100, "thousand": 1000, "million": 1e6, "billion": 1e9, "trillion": 1e12]

    /// "Twenty five minutes" becomes "25 minutes". Everything else stays how it was.
    static func digits(_ text: String) -> String {
        let words = Phrase.replace(#"\b(twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)-(one|two|three|four|five|six|seven|eight|nine)\b"#, in: text) { $0[1] + " " + $0[2] }.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = [], i = 0
        func bare(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        func number(_ s: String) -> Double? { s.contains(where: \.isNumber) ? Double(s.replacingOccurrences(of: ",", with: "")) : nil }
        while i < words.count {
            var total = 0.0, part = 0.0, at = i, saw = false, last = "", end = ""
            // What kind of word came before decides what can follow: "twenty five" is one number, "five twenty" is two.
            var room = Double.infinity
            while at < words.count {
                let w = bare(words[at]), next = at + 1 < words.count ? bare(words[at + 1]) : ""
                if let n = ones[w], n < room, !(n == 0 && saw) { part += n; room = 0; saw = true } else if let n = tens[w], room > 99 { part += n; room = 10; saw = true } else if !saw, let n = number(w), scales[next] != nil { part = n; room = 0; saw = true } else if let n = scales[w], saw || ["a", "one"].contains(last) {
                    if n == 100 { part = max(part, 1) * 100; room = 100 } else { total += max(part, 1) * n; part = 0; room = .infinity }
                    saw = true
                } else if !saw, w == "a", scales[next] != nil { last = "a"; at += 1; continue } else if saw, w == "and", scales[last] != nil, ones[next] != nil || tens[next] != nil { at += 1; continue } else { break }
                last = w
                end = String(words[at].reversed().prefix { $0.isPunctuation }.reversed())
                at += 1
                if !end.isEmpty { break }
            }
            guard saw else { out.append(words[i]); i += 1; continue }
            var written = write(total + part).replacingOccurrences(of: ",", with: "")
            // "Three point one four."
            if end.isEmpty, at + 1 < words.count, bare(words[at]) == "point" {
                var decimals = "", d = at + 1
                while d < words.count {
                    let w = bare(words[d])
                    if let n = ones[w], n < 10 { decimals += "\(Int(n))" } else if decimals.isEmpty, w.allSatisfy(\.isNumber), !w.isEmpty { decimals = w } else if decimals.isEmpty, let n = tens[w] ?? ones[w] { decimals = "\(Int(n))" } else { break }
                    end = String(words[d].reversed().prefix { $0.isPunctuation }.reversed())
                    d += 1
                    if !end.isEmpty { break }
                }
                if !decimals.isEmpty { written += "." + decimals; at = d }
            }
            out.append(written + end)
            i = at
        }
        return Phrase.replace(#"(?:\bpoint|(?<=\d) point) (\d+)\b"#, in: out.joined(separator: " ")) { "." + $0[1] }.replacingOccurrences(of: #"(\d) \.(\d)"#, with: "$1.$2", options: .regularExpression)
    }

    static func write(_ v: Double, money: Bool = false) -> String {
        if v != 0, abs(v) >= 1e15 || abs(v) < 1e-6 {
            let parts = String(format: "%.4e", v).split(separator: "e"), up = String(Int(parts[1])!).map { ["-": "⁻", "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"][$0] ?? "" }.joined()
            return write(Double(parts[0])!) + " × 10" + up
        }
        let isWhole = v == v.rounded()
        return v.formatted(.number.precision(.fractionLength(money ? (isWhole ? 0...0 : 2...2) : 0...(abs(v) < 0.01 ? 8 : 6))).locale(.init(identifier: "en_US"))).replacingOccurrences(of: "-", with: "−")
    }

    // MARK: Reading

    private enum Token: Equatable { case number(Double), op(Character), root(Double), percent, power(Double), open, close, that, bang }

    private static let asks = #"^(?:(?:hey|so|and|okay|ok|now|then|wait|no|well),? )*(?:(?:what(?= \d)|what(?:['’]?s| is| was| are| were| would| does| do| about| if it['’]s)(?: be)?|how much(?: is| are| would)?(?: be)?|how about|calculate|compute|solve|work out|figure out|do the math on|tell me(?: what)?|do you know what)\b(?: the answer to| the total of| the result of)?(?: is\b)? ?)+"#
    private static let ends = #"(?:,? (?:equals?(?: to)?|make|makes|come(?:s)? (?:out )?to|is|be|again|please|then|now|though|exactly|altogether|in total|total))+$"#
    static let that = #"(?:that|it|this|the (?:last |previous )?(?:answer|result|total|number|one)|the last (?:one|thing))"#

    /// The sum in what was said. `last` is the answer from before, and `isFresh` means it was only just given.
    static func read(_ said: String, last: Answer? = nil, isFresh: Bool = false) -> Answer? {
        var s = Phrase.replace(#"\s+"#, in: said.lowercased().replacingOccurrences(of: "’", with: "'")) { _ in " " }.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".,!?")))
        let bare = Phrase.replace(asks, in: s) { _ in "" }, isAsked = bare != s
        s = Phrase.replace(ends, in: bare) { _ in "" }.trimmingCharacters(in: .whitespaces)
        // "What was that again?"
        if isAsked, let last, Phrase.matches("^" + that + "$", s), Phrase.matches(#"\bwhat was\b|\bagain\b|\banswer|\bresult|\btotal"#, said) { return last }
        guard s.count < 160, Phrase.matches(#"\d|\b(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\w+teen|\w+ty|hundred|thousand|million|billion|half|third|quarter|double|triple|square|cube|halve)\b"#, s) else { return nil }
        let money = s.contains("$") || Phrase.matches(#"\b(?:dollars?|bucks)\b"#, s)
        s = digits(s.replacingOccurrences(of: "$", with: ""))
        func swap(_ pattern: String, _ new: String) { s = s.replacingOccurrences(of: pattern, with: new, options: .regularExpression) }
        swap(#"(?<=\d),(?=\d{3}\b)"#, "")
        swap(#"\b(?:dollars?|bucks|cents)\b"#, "")

        // "What percent of 80 is 20", "20 is what percent of 80".
        for (pattern, whole, part) in [(#"^(?:what )?(?:percent|percentage|%) of (\S+) (?:is|are) (\S+)$"#, 1, 2), (#"^(\S+) (?:is|out of) (?:what )?(?:percent|percentage|%) of (\S+)$"#, 2, 1), (#"^(\S+) out of (\S+)(?: as a| in)? (?:percent|percentage|%)$"#, 2, 1)] {
            guard let regex = try? NSRegularExpression(pattern: pattern), let m = regex.firstMatch(in: Phrase.replace("^what ", in: s) { _ in "" }, range: NSRange(location: 0, length: (Phrase.replace("^what ", in: s) { _ in "" } as NSString).length)) else { continue }
            let ns = Phrase.replace("^what ", in: s) { _ in "" } as NSString
            func value(_ i: Int) -> Double? { let w = ns.substring(with: m.range(at: i)); return Double(w) ?? (Phrase.matches("^" + that + "$", w) ? last?.value : nil) }
            guard let w = value(whole), let p = value(part) else { continue }
            return Answer(asked: "\(write(p)) out of \(write(w))", value: tidy(p / w * 100), isPercent: true)
        }

        // Said as something to do.
        swap(#"^the "#, "")
        swap(#"^(?:add|adding) (.+?) (?:to|onto) (.+)$"#, "$2 + $1")
        swap(#"^(?:add|adding) (.+?) and (.+)$"#, "$1 + $2")
        swap(#"^(?:add|adding) (.+)$"#, "that + $1")
        swap(#"^(?:subtract|take away|take|deduct) (.+?) (?:from|off|away from) (.+)$"#, "$2 - $1")
        swap(#"^(?:subtract|take away|take off|deduct) (.+)$"#, "that - $1")
        swap(#"^(?:multiply|times) (.+?) by (.+)$"#, "$1 * $2")
        swap(#"^(?:divide|split) (.+?) (?:by|into|between) (.+)$"#, "$1 / $2")
        swap(#"^(?:multiply|multiplied) by (.+)$"#, "that * $1")
        swap(#"^(?:divide|divided|split) by (.+)$"#, "that / $1")
        swap(#"^(?:halve (.+)|cut (.+) in half)$"#, "( $1$2 ) / 2")
        swap(#"^double (.+)$"#, "2 * ( $1 )")
        swap(#"^triple (.+)$"#, "3 * ( $1 )")
        swap(#"^square (?!root)(.+)$"#, "( $1 ) squared")
        swap(#"^cube (?!root)(.+)$"#, "( $1 ) cubed")
        swap(#"\b(?:sum of|total of) (\S+) and (\S+)"#, "$1 + $2")
        swap(#"\bproduct of (\S+) and (\S+)"#, "$1 * $2")
        swap(#"\bdifference between (\S+) and (\S+)"#, "$1 - $2")
        for (i, name) in ["second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"].enumerated() { swap(#"\bto the \#(name)(?: power)?\b"#, "^ \(i + 2)") }
        swap(#"\b(\d+) and (?:a|1) half\b"#, "$1.5")
        swap(#"\b(\d+) and (?:a|1) quarter\b"#, "$1.25")
        swap(#"\b(\d+) (halves|thirds|quarters|fourths|fifths|tenths)\b"#, "$1 $2")
        for (names, n) in [("half|halves", 2), ("third|thirds", 3), ("quarter|quarters|fourth|fourths", 4), ("fifth|fifths", 5), ("tenth|tenths", 10)] {
            swap(#"\b(\d+) (?:"# + names + #")\b"#, "( $1 / \(n) )")
            swap(#"\b(?:a |1 )?(?:"# + names + #")\b"#, "( 1 / \(n) )")
        }
        // Words that mean a sign.
        for (pattern, sign) in [(#"\b(?:plus|added to|and then add)\b"#, " + "), (#"\b(?:minus|subtract|less|take away)\b"#, " - "), (#"\b(?:multiplied by|times)\b|[×*]"#, " * "), (#"(?<=\d) ?x ?(?=\d)"#, " * "), (#"\b(?:divided by|over|divide by)\b|÷| / "#, " / "),
                                (#"\b(?:mod|modulo)\b"#, " m "), (#"\bsquare root(?: of)?|\broot of\b|√"#, " r "), (#"\bcube root(?: of)?"#, " c "), (#"\bsquared\b|²"#, " s "), (#"\bcubed\b|³"#, " u "),
                                (#"\b(?:(?:raised )?to the (?:power(?: of)?)|to the)(?= -?\d)|\^"#, " ^ "), (#"(?<=\d)(?:st|nd|rd|th)(?: power)?\b"#, " "), (#"\bpercent off(?: of)?\b|% off(?: of)?\b"#, " o "), (#"\bper ?cent\b|%"#, " % "),
                                (#"\b(?:tip on|tax on|of)\b"#, " f "), (#"\bfactorial\b"#, " ! "), (#"\bnegative (?=\d)"#, " -"), (#"\ba dozen\b|\bdozen\b"#, " 12 "), (#"\b"# + that + #"\b"#, " @ "), (#"([()+!])"#, " $1 "), (#"\ba (?=\d)|\ban? (?=@)"#, " ")] { swap(pattern, sign) }
        swap(#"(?<=[\d)@%]) - ?(?=[\d(@.])"#, " - ")

        var tokens: [Token] = []
        for word in s.split(separator: " ").map(String.init) {
            switch word {
            case "+", "-", "*", "/", "m", "f", "o", "^": tokens.append(.op(Character(word)))
            case "r": tokens.append(.root(2))
            case "c": tokens.append(.root(3))
            case "s": tokens.append(.power(2))
            case "u": tokens.append(.power(3))
            case "%": tokens.append(.percent)
            case "!": tokens.append(.bang)
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "@": tokens.append(.that)
            default:
                guard word.allSatisfy({ $0.isNumber || ".-".contains($0) }), let n = Double(word) else { return nil }
                tokens.append(.number(n))
            }
        }
        // "Plus 22" carries on from the last answer, for a little while.
        let usesLast = tokens.contains(.that)
        if case .op(let first)? = tokens.first, "+-*/^".contains(first), !usesLast { guard last != nil, isFresh || isAsked else { return nil }; tokens.insert(.that, at: 0) } else if case .power? = tokens.first { guard last != nil, isFresh || isAsked else { return nil }; tokens.insert(.that, at: 0) }
        let carries = tokens.contains(.that)
        guard carries ? last != nil && (isAsked || isFresh) : isAsked else { return nil }
        guard tokens.contains(where: { if case .number = $0 { false } else if [.that, .open, .close].contains($0) { false } else { true } }) else { return nil }

        var reader = Reader(tokens: tokens, last: last?.value ?? 0)
        guard let value = reader.sum(), reader.at == tokens.count else { return nil }
        return Answer(asked: reader.written(), value: value.isFinite ? tidy(value) : value, isMoney: money || (carries && last?.isMoney == true))
    }

    /// 0.1 + 0.2 is 0.3.
    private static func tidy(_ v: Double) -> Double { v == 0 || !v.isFinite ? v : Double(String(format: "%.12g", v)) ?? v }

    private struct Reader {
        let tokens: [Token], last: Double
        var at = 0
        private var now: Token? { at < tokens.count ? tokens[at] : nil }
        private mutating func takes(_ t: Token) -> Bool { if now == t { at += 1; return true }; return false }
        init(tokens: [Token], last: Double) { self.tokens = tokens; self.last = last }

        mutating func sum() -> Double? {
            guard var left = product() else { return nil }
            while true {
                let sign: Double
                if takes(.op("+")) { sign = 1 } else if takes(.op("-")) { sign = -1 } else { return left }
                // "50 plus 10 percent" means 10 percent of the 50.
                let start = at
                guard let right = product() else { return nil }
                if tokens[at - 1] == .percent, at - start == 2 { left += sign * left * right } else { left += sign * right }
            }
        }
        private mutating func product() -> Double? {
            guard var left = power() else { return nil }
            while true {
                if takes(.op("*")) || takes(.op("f")) { guard let r = power() else { return nil }; left *= r } else if takes(.op("/")) { guard let r = power() else { return nil }; left = r == 0 ? .nan : left / r } else if takes(.op("m")) { guard let r = power() else { return nil }; left = r == 0 ? .nan : left.truncatingRemainder(dividingBy: r) } else if takes(.op("o")) { guard let r = power() else { return nil }; left = r * (1 - left / 100) } else { return left }
            }
        }
        private mutating func power() -> Double? {
            guard let base = one() else { return nil }
            if takes(.op("^")) { guard let up = power() else { return nil }; return pow(base, up) }
            return base
        }
        private mutating func one() -> Double? {
            if case .root(let n)? = now {
                at += 1
                guard let v = one(), v >= 0 || n == 3 else { return nil }
                return n == 2 ? v.squareRoot() : cbrt(v)
            }
            if takes(.op("-")) { return one().map { -$0 } }
            var v: Double
            if case .number(let n)? = now { at += 1; v = n } else if takes(.that) { v = last } else if takes(.open) { guard let inner = sum(), takes(.close) else { return nil }; v = inner } else { return nil }
            while true {
                if takes(.percent) { v /= 100 } else if case .power(let n)? = now { at += 1; v = pow(v, n) } else if takes(.bang) { guard v >= 0, v <= 170, v == v.rounded() else { return nil }; v = v < 2 ? 1 : (2...Int(v)).reduce(1) { $0 * Double($1) } } else { return v }
            }
        }

        func written() -> String {
            var out = ""
            for (i, t) in tokens.enumerated() {
                let first = i == 0
                switch t {
                case .number(let n): out += (first || out.hasSuffix("(") || out.hasSuffix("√") || out.hasSuffix("^") ? "" : " ") + Sum.write(n)
                case .that: out += (first || out.hasSuffix("(") || out.hasSuffix("√") ? "" : " ") + Sum.write(last)
                case .op(let o): out += o == "^" ? "^" : " " + (["+": "+", "-": "−", "*": "×", "/": "÷", "m": "mod", "f": "of", "o": "% off"][o] ?? "")
                case .root(let n): out += (first ? "" : " ") + (n == 2 ? "√" : "∛")
                case .percent: out += "%"
                case .power(let n): out += n == 2 ? "²" : "³"
                case .open: out += (first ? "" : " ") + "("
                case .close: out += ")"
                case .bang: out += "!"
                }
            }
            return out.replacingOccurrences(of: " % off", with: "% off").replacingOccurrences(of: "∛ ", with: "∛")
        }
    }
}
