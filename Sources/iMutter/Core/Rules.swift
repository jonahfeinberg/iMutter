import AppKit
import Foundation
import NaturalLanguage

/// Where the words are going.
struct Place: Sendable {
    enum Format: Sendable { case rich, markdown, plain }
    var bundle = ""
    var appName = ""
    /// Text just before the cursor. Nil when the app doesn't say.
    var before: String?
    /// Text just after the cursor.
    var after: String?
    var nearbyNames: [String] = []
    /// The website, for browsers.
    var site = ""
    var box = Screen.Box.text

    static let codeApps: Set<String> = ["com.microsoft.VSCode", "com.apple.dt.Xcode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.sublimetext.4", "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.panic.Nova"]
    static let terminals: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty"]
    var isCode: Bool { Self.codeApps.contains(bundle) || isTerminal || isOn(["replit.com", "github.dev", "vscode.dev", "leetcode.com", "codesandbox.io", "stackblitz.com", "colab.research.google.com", "codepen.io"]) }
    private func isOn(_ sites: [String]) -> Bool { !site.isEmpty && sites.contains { site == $0 || site.hasSuffix("." + $0) } }
    /// Where people text or write email in a browser.
    var isChatSite: Bool { isOn(["discord.com", "web.whatsapp.com", "messenger.com", "instagram.com", "messages.google.com", "web.telegram.org", "web.snapchat.com", "x.com", "twitter.com", "threads.net", "threads.com"]) }
    var isMailSite: Bool { isOn(["mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.yahoo.com", "mail.proton.me", "icloud.com"]) }
    var isTerminal: Bool { Self.terminals.contains(bundle) }
    var format: Format {
        if ["com.hnc.Discord", "md.obsidian", "com.tinyspeck.slackmacgap", "com.anthropic.claudefordesktop", "com.openai.chat"].contains(bundle) || isOn(["discord.com", "github.com", "claude.ai", "chatgpt.com", "app.slack.com", "reddit.com", "gemini.google.com", "stackoverflow.com"]) { return .markdown }
        if ["com.apple.Notes", "com.apple.mail", "com.apple.TextEdit", "com.apple.iWork.Pages", "com.microsoft.Word", "com.microsoft.Outlook"].contains(bundle) { return .rich }
        return .plain
    }
}

/// Everything that can be done without the language model.
enum Rules {
    struct Result: Equatable {
        var text = ""
        /// Pieces to make bold afterwards, in apps that can.
        var bold: [String] = []
        var wantedBold = false
        /// The first [blank] of a snippet, to select afterwards.
        var blank: String?
    }

    /// Turns cleaned words into exactly what goes into the app.
    static func finish(_ text: String, choices c: Choices, place: Place, clipboard: String? = nil, isFinal: Bool = true, literal: Bool = false) -> Result {
        var s = fixNames(text, c, place)
        if !literal {
            s = Quotes.settle(Quotes.write(s))
            // The screen may show an address with capitals, but nobody types it that way.
            s = small(s, keeping: Set(c.words.map(\.word)))
            s = snippets(s, c)
            s = emoji(s)
            // No period after an emoji.
            s = Phrase.replace(#"([\x{1F300}-\x{1FAFF}\x{2600}-\x{27BF}]\x{FE0F}?)\.(?=\s|$)"#, in: s) { $0[1] }
            if let clipboard { s = Phrase.replace(#"\b(paste|insert) (my |the )?clipboard( here)?\b"#, in: s) { _ in clipboard } }
            s = Phrase.replace(#"[,.]?(?:\s+|^)"# + Spoken.about + #"\bnew paragraph\b(?! (?:about|for|on|that|with)\b)[,.]?\s*"#, in: s) { _ in "\n\n" }
            s = Phrase.replace(#"[,.]?(?:\s+|^)"# + Spoken.about + #"\bnew ?line\b(?! of\b)[,.]?\s*"#, in: s) { _ in "\n" }
        }
        var result = Result()
        s = Phrase.replace(#"\*\*(.+?)\*\*"#, in: s) { parts in
            result.wantedBold = true
            if place.format == .rich { result.bold.append(parts[1]) }
            return place.format == .markdown ? parts[0] : parts[1]
        }
        if !literal {
            if isFinal, isLetter(place, c) { s = Spoken.letter(s) }
            s = style(s, c, place, isFinal: isFinal)
        }
        if place.isTerminal { s = s.replacingOccurrences(of: "\n", with: " ") }
        if !literal, isFinal { s = boxed(s, place) }
        result.text = continuing(s, c, place)
        if let blank = result.text.range(of: #"\[[^\]\n]+\]"#, options: .regularExpression).map({ String(result.text[$0]) }), c.snippets.contains(where: { $0.get.contains(blank) }) { result.blank = blank }
        return result
    }

    static func styleFor(_ place: Place, _ c: Choices) -> WritingStyle? {
        let name = c.styleForApp[place.bundle] ?? (place.isChatSite ? "Texting" : place.isMailSite ? "Email" : c.otherStyle)
        return c.styles.first { $0.name == name } ?? c.styles.first { $0.name == c.otherStyle }
    }

    /// Email gets its hello and goodbye on their own lines.
    static func isLetter(_ place: Place, _ c: Choices) -> Bool { c.makesParagraphs && place.box == .text && (["com.apple.mail", "com.microsoft.Outlook", "com.readdle.SparkDesktop", "com.superhuman.electron"].contains(place.bundle) || place.isMailSite) }

    /// Long dictations get paragraphs, except in chats, code and small boxes.
    static func wantsParagraphs(_ place: Place, _ c: Choices) -> Bool { c.makesParagraphs && place.box == .text && !place.isCode && !place.isChatSite && styleFor(place, c)?.name != "Texting" }

    /// Search bars and address boxes don't want a sentence.
    private static func boxed(_ text: String, _ place: Place) -> String {
        guard place.box != .text else { return text }
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.last == ".", !s.hasSuffix("..") { s.removeLast() }
        if s.hasSuffix(".\"") { s = s.dropLast(2) + "\"" }
        // One address on its own is all lowercase.
        if place.box != .search || Phrase.matches(#"^\S+\.\w{2,}$"#, s), !s.contains(" ") { s = s.lowercased() }
        return s
    }

    static func style(_ text: String, _ c: Choices, _ place: Place, isFinal: Bool) -> String {
        guard let style = styleFor(place, c), !text.contains("```") else { return text }
        return style.apply(style.feel.apply(text), keeping: Set(c.words.map(\.word)), isFinal: isFinal)
    }

    /// Capital or not, space or not, so new words fit onto what is already there.
    static func continuing(_ text: String, _ c: Choices, _ place: Place) -> String {
        starting(ending(text, place), c, place)
    }

    /// In the middle of a sentence, new words don't end it, and they keep a space before what follows.
    private static func ending(_ text: String, _ place: Place) -> String {
        guard let after = place.after, let next = after.first, !next.isNewline, !text.isEmpty else { return text }
        var s = text
        while s.last == " " { s.removeLast() }
        if let solid = after.first(where: { $0 != " " && $0 != "\u{A0}" }), solid.isLowercase || ",;:.?!)".contains(solid) {
            while let last = s.last, ".,?".contains(last), !s.hasSuffix("..") { s.removeLast() }
        }
        if let last = s.last, !last.isWhitespace, next.isLetter || next.isNumber { s += " " }
        return s
    }

    private static func starting(_ text: String, _ c: Choices, _ place: Place) -> String {
        var text = text
        // The space from last time, when this carries on from an earlier dictation.
        if place.before?.isEmpty == false { while text.first == " " { text.removeFirst() } }
        guard let before = place.before, let last = before.last, let start = text.first, !start.isWhitespace else { return text }
        var s = text
        let solid = before.last { !$0.isWhitespace }
        if let solid, !last.isNewline, solid.isLetter || solid.isNumber || ",;-–—(".contains(solid), let first = s.first, first.isUppercase {
            let word = String(s.prefix { $0.isLetter || $0 == "'" })
            if !["I", "I'm", "I'll", "I've", "I'd"].contains(word), !(word.count > 1 && word == word.uppercased()), !c.words.contains(where: { $0.word == word }), !isName(word) { s = first.lowercased() + s.dropFirst() }
        }
        if !last.isWhitespace, !"([{\"“‘/@#".contains(last), let first = s.first, !",.!?;:)".contains(first), !first.isNewline { s = " " + s }
        return s
    }

    /// True for names like "Maya": words the dictionary doesn't know without a capital.
    static func isProper(_ word: String) -> Bool {
        guard word.count > 1 else { return false }
        let checker = NSSpellChecker.shared
        return checker.checkSpelling(of: word.lowercased(), startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound
    }

    /// Not a word or a known name, with or without a capital.
    static func isUnknown(_ word: String) -> Bool {
        isProper(word) && NSSpellChecker.shared.checkSpelling(of: word.prefix(1).uppercased() + word.dropFirst().lowercased(), startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound
    }

    /// True for people and places, even ones that are also in the dictionary, like "Maya".
    static func isName(_ word: String) -> Bool {
        let bare = word.replacingOccurrences(of: #"['’]s$"#, with: "", options: .regularExpression)
        guard isProper(bare) else {
            // Also everyday words.
            if ["will", "mark", "may", "can", "hope", "bill", "rose", "art", "joy", "faith", "grace", "chase", "drew", "summer", "sunny", "rich", "frank", "pat", "rob", "sue"].contains(bare.lowercased()) { return false }
            let tagger = NLTagger(tagSchemes: [.nameType])
            let text = "I saw \(bare) today."
            tagger.string = text
            let tag = tagger.tag(at: text.index(text.startIndex, offsetBy: 6), unit: .word, scheme: .nameType).0
            return tag == .personalName || tag == .placeName
        }
        return true
    }

    static func snippets(_ text: String, _ c: Choices) -> String {
        var s = text
        for snippet in c.snippets.sorted(by: { $0.say.count > $1.say.count }) where !snippet.say.isEmpty {
            let say = NSRegularExpression.escapedPattern(for: snippet.say).replacingOccurrences(of: "\\ ", with: " ")
            // A snippet that is a whole sentence also takes over its period.
            if Phrase.matches(#"^\W*"# + say + #"\W*$"#, s) { return snippet.get }
            s = Phrase.replace(#"\b"# + say + #"\b"#, in: s) { _ in
                // Mid-sentence, "Running late" loses its capital.
                guard Phrase.matches(#"\w,? "# + say + #"\b"#, s), let first = snippet.get.first, first.isUppercase, snippet.get.dropFirst().first?.isLowercase == true else { return snippet.get }
                return first.lowercased() + snippet.get.dropFirst()
            }
        }
        return s
    }

    // MARK: Emoji

    private static let nicknames: [String: String] = [
        "fire": "🔥", "skull": "💀", "crying laughing": "😂", "laughing crying": "😂", "laughing": "😂", "crying": "😭", "sobbing": "😭", "heart": "❤️", "red heart": "❤️",
        "thumbs up": "👍", "thumbs down": "👎", "party popper": "🎉", "party": "🎉", "melting": "🫠", "melting face": "🫠", "praying": "🙏", "pray": "🙏", "hundred": "💯", "one hundred": "💯", "100": "💯",
        "eyes": "👀", "sunglasses": "😎", "cool": "😎", "thinking": "🤔", "shrug": "🤷", "facepalm": "🤦", "clap": "👏", "clapping": "👏", "wave": "👋", "waving": "👋", "smile": "😊", "smiley": "😊", "smiley face": "😊",
        "wink": "😉", "winking": "😉", "angry": "😠", "sad": "😢", "heart eyes": "😍", "kissing": "😘", "rocket": "🚀", "star": "⭐️", "sparkles": "✨", "sparkle": "✨", "check mark": "✅", "checkmark": "✅", "x": "❌",
        "salute": "🫡", "saluting": "🫡", "clown": "🤡", "ghost": "👻", "moon": "🌙", "sun": "☀️", "pizza": "🍕", "dog": "🐶", "cat": "🐱", "poop": "💩", "flex": "💪", "muscle": "💪", "handshake": "🤝", "peace": "✌️", "peace sign": "✌️", "ok": "👌", "okay": "👌",
        "mind blown": "🤯", "nerd": "🤓", "rolling eyes": "🙄", "eye roll": "🙄", "upside down": "🙃", "upside down smile": "🙃", "side eye": "👀", "sleeping": "😴", "sleepy": "😴", "sick": "🤢", "scared": "😨", "shocked": "😱", "screaming": "😱",
    ]
    private static let official: [String: String] = {
        var found: [String: String] = [:]
        for range in [0x1F300...0x1FAFF, 0x2600...0x27BF] {
            for code in range {
                guard let u = Unicode.Scalar(code), u.properties.isEmoji, let name = u.properties.name?.lowercased() else { continue }
                found[name] = u.properties.isEmojiPresentation ? String(u) : String(u) + "\u{FE0F}"
            }
        }
        return found
    }()

    static func emojiNamed(_ name: String) -> String? {
        let n = name.lowercased().trimmingCharacters(in: .whitespaces)
        return nicknames[n] ?? official[n] ?? official[n + " face"] ?? official["face with " + n]
    }

    /// "fire emoji" becomes 🔥. Tries the longest name first.
    /// Before cleaning, only names of two words or more, since the model can tell what kind of "wave emoji" fits.
    static func emoji(_ s: String, isEarly: Bool = false) -> String {
        Phrase.replace(#"((?:[\w-]+ ){0,3}[\w-]+),? emoji\b[,.]?"#, in: s) { parts in
            let words = parts[1].split(separator: " ").map(String.init)
            for start in words.indices where !isEarly || (start < words.count - 1 && !(start > 0 && ["the", "a", "an", "that", "this"].contains(words[start - 1].lowercased()))) { if let e = emojiNamed(words[start...].joined(separator: " ")) { return (words[..<start] + [e]).joined(separator: " ") } }
            return nil
        }
    }

    // MARK: Names

    /// What was heard, with the things only the exact words can tell sorted out before any cleaning.
    static func heard(_ text: String, _ c: Choices, _ place: Place, literal: Bool = false) -> String {
        let s = Phrases.fix(Brands.fix(been(text, c, place)), c.phrases)
        return literal ? s : emoji(addresses(Spoken.ends(marks(s))), isEarly: true)
    }

    /// "My site is Mr. Feinberg dot com" is mrfeinberg.com. Only for what's plainly one address.
    static func addresses(_ text: String) -> String {
        let s = Phrase.replace(#"\b(mister|mr\.?|missus|mrs\.?|doctor|dr\.?) ?([\p{L}\d-]+)(?: dot |\.)("# + ends + #")\b"#, in: text) { p in
            let title = p[1].lowercased().replacingOccurrences(of: ".", with: "")
            return (["mister": "mr", "missus": "mrs", "doctor": "dr"][title] ?? title) + (p[2] + "." + p[3]).lowercased()
        }
        return small(s)
    }

    private static let ends = "com|org|net|io|dev|edu|gov|app|co|ai|me|tv"
    /// The speech model likes capitals, but websites and emails don't have them.
    static func small(_ text: String, keeping known: Set<String> = []) -> String {
        Phrase.replace(#"(?<![\w@.])(?:[\w+-]+(?:\.[\w+-]+)*@)?[\p{L}\d][\p{L}\d-]*(?:\.[\p{L}\d-]+)*\.(?:"# + ends + #")(?![\w.]\w|\w)"#, in: text) { known.contains($0[0]) ? nil : $0[0].lowercased() }
    }

    /// "How's your day been? Question mark." The speech model adds its own punctuation, so the spoken mark takes its place.
    static func marks(_ text: String) -> String {
        // "Put a question mark there" and "that comma" are about the mark.
        let about = #"(?<!\b(?:a|an|the|that|this|my|your|his|her|their|our|its|no|any|every|each|another|extra|one|two|three|missing|big|giant|red|with|without|of|say|said|says|word|called|and|or|oxford)[ ,])(?<!\b(?:put|use|add|need|type|want|have|has|had|got|see|forgot|remove|delete|change|replace)[ ,])"#
        let after = #"\b(?!['’-])(?!,? (?:emoji|symbol|sign|button|key|splice)s?\b)"#
        let names = ["question mark": "?", "exclamation point": "!", "exclamation mark": "!", "comma": ",", "period": ".", "full stop": "."]
        // "During that period" is common, so these two only count when they stand by themselves.
        let pattern = #"(?:(^|[^\s,.?!])([\s,.?!]*)"# + about + #"\b((?:question mark|exclamation (?:point|mark)|comma)(?:[\s,.?!]+(?:question mark|exclamation (?:point|mark)))*)"# + after + #"|(\S)([,.?!]+\s+)(period|full stop)(?=\s*(?:[,.?!]|$)))[,.?!]*(\s*)(\p{L}?)"#
        return Phrase.replace(pattern, in: text) { p in
            let isStrong = p[6].isEmpty, start = isStrong ? p[1] : p[4], spaces = isStrong ? p[2] : p[5], mark = Phrase.replace(#"[\s,.?!]*\b(question mark|exclamation (?:point|mark)|comma|period|full stop)"#, in: isStrong ? p[3] : p[6]) { names[$0[1].lowercased()] }
            if start.isEmpty, mark == "," || !p[8].isEmpty { return nil }
            // A capital that was only there because of the speech model's own full stop goes away after a comma.
            let next = mark != "," ? p[8].uppercased() : p[8] == "I" || !spaces.contains(where: { ".?!".contains($0) }) && !p[0].contains(". ") ? p[8] : p[8].lowercased()
            return start + mark + (next.isEmpty ? p[7] : " " + next)
        }
    }

    /// Runs on the words as heard, before any cleaning, so "I meant the name Ben" can still change it back.
    /// "How's your day, Ben?" is almost always "been", which sounds the same in an American accent. Unless there's a Ben around.
    static func been(_ text: String, _ c: Choices, _ place: Place) -> String {
        guard text.contains("Ben"), !c.words.contains(where: { $0.word == "Ben" }), !(c.usesNearbyText && (place.nearbyNames.contains("Ben") || Phrase.matches(#"\bBen\b"#, place.before ?? ""))) else { return text }
        let time = "day|night|morning|afternoon|evening|week|weekend|month|year|summer|winter|spring|fall|break|vacation|trip|life|school|work|class|practice|sleep"
        return Phrase.replace(#"\b(how(?:['’]s| has) (?:(?:your|the|his|her|their|everyone['’]s) (?:\w+ )?(?:"# + time + #")|everything|it|life|school|work)|how(?:['’]ve| have) (?:you|things|they|you guys|you all|y['’]all|the kids)),? Ben\b(?!['’])"#, in: text) { $0[1] + " been" }
    }

    static func fixNames(_ text: String, _ c: Choices, _ place: Place) -> String {
        var s = Phrases.fix(Brands.fix(text), c.phrases)
        for known in c.words {
            for heard in known.heardAs where !heard.isEmpty { s = Phrase.replace(#"\b"# + NSRegularExpression.escapedPattern(for: heard) + #"\b"#, in: s) { _ in known.word } }
            // Same letters, wrong capitals.
            if known.word.contains(where: \.isUppercase) { s = Phrase.replace(#"\b"# + NSRegularExpression.escapedPattern(for: known.word) + #"\b"#, in: s) { _ in known.word } }
        }
        let names = c.words.map(\.word) + (c.usesNearbyText ? place.nearbyNames : [])
        guard !names.isEmpty else { return s }
        return Phrase.replace(#"\b[A-Z][a-z]{2,}\b"#, in: s) { parts in
            let word = parts[0]
            // Only words the dictionary doesn't know can be a misheard name.
            guard word.first!.isUppercase, !names.contains(word), isProper(word) else { return nil }
            return names.filter { $0.count > 2 && Phrase.distance(sound($0), sound(word)) <= (word.count > 5 ? 1 : 0) && Phrase.distance($0.lowercased(), word.lowercased()) <= 2 }.min { Phrase.distance($0, word) < Phrase.distance($1, word) }
        }
    }

    /// A rough spelling of how a word sounds.
    static func sound(_ word: String) -> String {
        var s = word.lowercased()
        for (a, b) in [("ph", "f"), ("ck", "k"), ("c", "k"), ("q", "k"), ("z", "s"), ("y", "i"), ("ie", "i"), ("ee", "i"), ("ea", "i"), ("ai", "a"), ("ei", "a"), ("ou", "u"), ("oo", "u"), ("h", "")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }

    /// People and places named in the text around the cursor.
    static func names(in text: String) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for word in text.suffix(6000).split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init) where word.count > 2 && word.first!.isUppercase && word.dropFirst().allSatisfy(\.isLowercase) {
            if seen.insert(word).inserted, isProper(word) { out.append(word) }
            if out.count >= 60 { break }
        }
        return out
    }
}
