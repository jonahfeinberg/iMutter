import Foundation

/// Changes to the finished text that need the language model: paragraphs, and a more formal way of putting things.
/// They're asked after the same instructions as cleaning, which the model already has in its head, so they're quick.
extension Cleaner {
    private static func numbered(_ sentences: [String]) -> String { "[Which sentences start a new paragraph?]\n" + sentences.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n") }
    private static let paragraphShots: [(String, String)] = [
        (numbered(["The trip was great.", "We saw two lakes and a bear.", "Everyone slept well.", "On another note, the car needs new tires.", "The front ones are almost flat.", "Can you call the shop?"]), "4"),
        (numbered(["I made soup.", "It has carrots and beans in it.", "I added some salt.", "Then I let it cook for an hour.", "It tastes really good."]), "none"),
        (numbered(["The meeting moved to three.", "Please bring the drawings.", "We still have to pick a color.", "I like the green.", "Sam likes the blue.", "Lunch is on me today.", "Tell me what you want by eleven."]), "3, 6"),
    ]

    static func splits(_ text: String) -> [String]? {
        guard !text.contains("\n"), Phrase.words(text).count >= 55 else { return nil }
        let parts = Composer.sentences(text)
        return parts.count >= 4 && parts.count <= 60 ? parts : nil
    }

    /// The sentences that start a new paragraph, counted from 0.
    static func starts(_ parts: [String], _ r: CleanRules) async -> [Int] {
        guard let answer = try? await Thinker.shared.ask(prompt(r, more: paragraphShots) + [["role": "user", "content": numbered(parts)]], longest: 60), Phrase.matches(#"^[\d,\s]+\.?$"#, answer) else { return [] }
        let starts = Set(answer.split { !$0.isNumber }.compactMap { Int($0) }.filter { $0 > 1 && $0 <= parts.count }).sorted()
        // A new paragraph for nearly every sentence isn't one.
        guard starts.count * 2 <= parts.count else { return [] }
        var out: [Int] = [], last = 0
        for s in starts.map({ $0 - 1 }) where s - last > 1 || Phrase.words(parts[last..<s].joined(separator: " ")).count > 12 { out.append(s); last = s }
        return out
    }

    /// Breaks a long dictation where the subject changes. The words stay exactly the same.
    static func paragraphs(_ text: String, _ r: CleanRules) async -> String {
        guard let parts = splits(text) else { return text }
        let starts = await starts(parts, r)
        return parts.enumerated().map { ($0.offset == 0 ? "" : starts.contains($0.offset) ? "\n\n" : " ") + $0.element }.joined()
    }

    private static let formalMark = "[Say this formally, with the same meaning]\n"
    private static let formalShots: [(String, String)] = [
        ("Hey Priya, can you send me that thing by Friday? I kinda need it for the meeting.", "Hi Priya, could you please send me that by Friday? I need it for the meeting."),
        ("Yeah, that doesn't work for me. I'm super busy on Tuesday, so let's do 3:30 PM on Wednesday.", "Unfortunately, that does not work for me. I am very busy on Tuesday, so let us meet at 3:30 PM on Wednesday."),
        ("I messed up the order, my bad. I'll fix it tonight.", "I made a mistake with the order, and I apologize. I will correct it tonight."),
        ("The report is attached.", "The report is attached."),
    ].map { (formalMark + $0.0, $0.1) }

    static func formal(_ text: String, _ r: CleanRules) async -> String {
        guard Phrase.words(text).count >= 3, !text.contains("```"), let answer = try? await Thinker.shared.ask(prompt(r, more: formalShots) + [["role": "user", "content": formalMark + text]], longest: Phrase.words(text).count * 3 + 60) else { return Tone.neat.apply(text) }
        return keepsMeaning(answer, of: text) ? answer : Tone.neat.apply(text)
    }

    /// Every number and name has to still be there, and it can't have grown or shrunk much.
    static func keepsMeaning(_ new: String, of old: String) -> Bool {
        func numbers(_ s: String) -> [String] { s.split { !$0.isNumber }.map(String.init).sorted() }
        let a = Phrase.words(old), b = Phrase.words(new), got = Set(b.map(Phrase.bare))
        guard numbers(new) == numbers(old), b.count * 2 >= a.count, b.count <= a.count * 2 + 6, !new.contains("[Say this") else { return false }
        guard new.filter({ $0 == "?" }).count == old.filter({ $0 == "?" }).count else { return false }
        // Capitals in the middle of a sentence are names.
        for (word, next) in zip(a, a.dropFirst()) where word.last.map({ !".?!:".contains($0) }) == true && next.first!.isUppercase {
            let name = Phrase.bare(next)
            if name.count > 2, !["ill", "ive", "asap"].contains(name), !got.contains(name) { return false }
        }
        return true
    }
}

/// How formal the words themselves are. Only `formal` asks the language model; the rest is instant.
enum Tone: String, Codable, CaseIterable, Sendable {
    case mine = "As I say it", relaxed = "Relaxed", neat = "Neat", formal = "Formal"
    var about: String {
        switch self {
        case .mine: "Your words, untouched."
        case .relaxed: "“I am” becomes “I’m”, like you’d say it."
        case .neat: "“Gonna” becomes “going to”. The rest stays yours."
        case .formal: "Rewrites it more politely. Takes a moment longer."
        }
    }

    private static let slang: [(String, String)] = [
        ("gonna", "going to"), ("wanna", "want to"), ("kinda", "kind of"), ("sorta", "sort of"), ("lemme", "let me"), ("gimme", "give me"), ("dunno", "don't know"), ("outta", "out of"),
        ("(?:['’]cause|cuz|coz)", "because"), ("(?:yeah|yep|yup)", "yes"), ("(?:nope|nah)", "no"), ("y['’]all", "you all"), ("c['’]mon", "come on"), ("lotta", "lot of"), ("tryna", "trying to"), ("shoulda", "should have"), ("coulda", "could have"), ("woulda", "would have"), ("wassup", "what's up"),
    ]
    private static let short: [(String, String)] = [
        ("I am", "I'm"), ("I have been", "I've been"), ("I will", "I'll"), ("we are", "we're"), ("we will", "we'll"), ("you are", "you're"), ("they are", "they're"), ("it is", "it's"), ("that is", "that's"), ("he is", "he's"), ("she is", "she's"),
        ("do not", "don't"), ("does not", "doesn't"), ("did not", "didn't"), ("cannot", "can't"), ("will not", "won't"), ("is not", "isn't"), ("are not", "aren't"), ("was not", "wasn't"), ("could not", "couldn't"), ("should not", "shouldn't"), ("would not", "wouldn't"), ("have not", "haven't"), ("let us", "let's"),
    ]

    func apply(_ text: String) -> String {
        func swap(_ list: [(String, String)], _ s: String, after: String = "") -> String {
            list.reduce(s) { s, pair in Phrase.replace(#"(?<![\w'’])"# + pair.0 + #"(?![\w'’])"# + after, in: s) { p in p[0].first { $0.isLetter }!.isUppercase && !pair.0.hasPrefix("I ") ? pair.1.prefix(1).uppercased() + pair.1.dropFirst() : pair.1 } }
        }
        switch self {
        case .mine: return text
        // "Yes, it is." can't be shortened, so another word has to follow.
        case .relaxed: return swap(Self.short, text, after: #"(?= \w)"#)
        case .neat, .formal:
            var s = Phrase.replace(#"\b(I|you|we|they) gotta\b"#, in: text) { $0[1] + " have to" }
            s = Phrase.replace(#"\bgotta\b"#, in: s) { _ in "got to" }
            return swap(Self.slang, s)
        }
    }
}
