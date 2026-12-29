import Foundation

/// Things to do instead of type: "new tab", "go to Chrome", "send it".
///
/// An order is always everything that was said. "Open a new tab and look at this" in the middle of a message is just words.
enum Order: Equatable, Sendable {
    enum Move: String, CaseIterable, Sendable {
        case enter = "Pressed Enter"
        case newTab = "New tab", closeTab = "Closed the tab", reopenTab = "Brought the tab back", nextTab = "Next tab", lastTab = "Previous tab"
        case newWindow = "New window", closeWindow = "Closed the window", minimize = "Minimized", hide = "Hidden"
        case fullscreen = "Full screen", leaveFullscreen = "Left full screen"
        case back = "Went back", forward = "Went forward", reload = "Reloaded"
        case up = "Scrolled up", down = "Scrolled down", top = "Went to the top", bottom = "Went to the bottom", bigger = "Zoomed in", smaller = "Zoomed out"
        case undo = "Undid it", redo = "Redid it", copy = "Copied", paste = "Pasted", all = "Selected everything", save = "Saved"
    }
    case move(Move)
    case open(App)
    case quit(App?)
    case site(String)
    case tab(String)
    /// 1 is the first. 0 is the last.
    case tabNumber(Int)
    /// In a place such as "youtube", or wherever makes sense. No words means they're still to come.
    case search(String, on: String?)
    case sum(Sum.Answer)
    case typeAnswer
    case timer(seconds: Double, label: String)
    case stopTimer, timeLeft
    case remind(String, at: Date?, hasTime: Bool)
    case media(Media)
    case volume(Double)
    case click(String)
    /// Words for the app that was just opened.
    case type(String)
    case custom(Command)
    /// The video that's open.
    case transcribe, stopTranscribing
    /// Something on the screen, without saying "click": "start the timer".
    case press(Press)

    /// What an empty tab is called.
    static let newTab = "new tab"

    struct App: Equatable, Sendable { var name: String; var path: String }

    /// What's around, which decides what some words mean.
    struct Around: Sendable {
        var apps: [App] = []
        var before: String?
        var isBrowser = false
        /// Words are selected, so short things may be meant to replace them.
        var hasSelection = false
        /// Something was typed here a moment ago.
        var hasDraft = false
        /// The person's own commands.
        var commands: [Command] = []
        /// Something was done a moment ago, so "and search for whales" goes on from there.
        var justDid = false
        var isChat = false
        /// The last sum, and whether it was only just answered.
        var last: Sum.Answer?
        var isLastFresh = false
        var hasTimer = false
        /// A timer went off a moment ago.
        var hasRung = false
        /// Something is playing, or was a little while ago.
        var hasMusic = false
        /// A file or video is being turned into text.
        var isTranscribing = false
        var now = Date()

        /// Nothing is being written here, so "search for whales" can only be for the assistant.
        var wantsSearch: Bool { justDid || before == nil || (isBrowser && before?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true) }
    }

    // MARK: Reading

    private static let polite = #"(?:(?:um+|uh+|okay|ok|now|so|hey|and|then|also|wait|oh|well|alright|all right|please|just|can you|could you|would you|will you|go ahead and|i want you to|i want to|i wanna|let['’]s|i(?:['’]d| would) like to),? )*"#
    static let after = #"(?:,? (?:please|now|for me|real quick|again|thanks|thank you))*"#
    private static let the = #"(?:(?:this|that|the|my|current|a|an|this current|the current)(?: whole)? )?"#
    private static let goTo = #"(?:go(?: back| over)? to|switch(?: back| over)? to|take me(?: back)? to|bring up|pull up|show me|show|jump to|open(?: up)?|find)"#

    private static let moves: [(String, Move)] = [
        (#"(?:enter|(?:press|hit|click|push|tap) (?:enter|return|send)|(?:send|submit)(?: (?:it|this|that|the message|this message|my message))?)"#, .enter),
        (#"(?:(?:open|make|start|create|add|give me)(?: up)? )?(?:a |another )?(?:brand )?new tab"#, .newTab),
        (#"(?:open|give me) another tab"#, .newTab),
        (#"(?:go|switch|take me) to a (?:brand )?new tab"#, .newTab),
        ("(?:close|exit|leave|kill|get out of|get rid of|x out of|exit out of|close out of|close out) " + the + #"(?:tab|page|web ?page|site|web ?site)"#, .closeTab),
        (#"(?:reopen|bring back|restore|open|undo close) (?:that|the|my)(?: last| closed| last closed)? (?:tab|page)(?: back up| again| back| i just closed)"#, .reopenTab),
        (#"(?:reopen|bring back|restore) (?:that |the |my )?(?:last |closed |last closed |previous )?(?:tab|page)"#, .reopenTab),
        (#"(?:(?:go to|switch to|show) )?(?:the )?next tab"#, .nextTab),
        (#"(?:(?:go(?: back)? to|switch(?: back)? to|show) )?(?:the )?previous tab"#, .lastTab),
        (#"(?:(?:open|make|start|create)(?: up)? )?(?:a |another )?new window"#, .newWindow),
        ("(?:close|exit|get rid of|get out of) " + the + "window", .closeWindow),
        ("minimize(?: " + the + "(?:window|app)| this| it)?", .minimize),
        ("hide " + the + "(?:window|app)", .hide),
        (#"(?:(?:exit|leave|get out of|close|end|stop|turn off|go out of) (?:the )?full ?screen(?: mode)?|un[ -]?full ?screen)"#, .leaveFullscreen),
        (#"(?:make|have) (?:this|the|my) window (?:take up|fill|cover) the (?:full|whole|entire) screen"#, .fullscreen),
        (#"(?:(?:go|enter|make (?:this|it|the window|this window)|turn on|put (?:this|it) in(?:to)?|go in(?:to)?) )?full ?screen(?: mode| this| it| this window| the window)?"#, .fullscreen),
        (#"go back(?: (?:a|one|to the (?:last|previous)) page)?"#, .back),
        (#"go forward(?: (?:a|one) page)?"#, .forward),
        ("(?:reload|refresh)(?: " + the + "(?:page|tab|site|website)| this| it)?", .reload),
        (#"scroll up(?: a (?:bit|little))?"#, .up), (#"(?:scroll|page) down(?: a (?:bit|little))?"#, .down), (#"page up"#, .up),
        (#"(?:go|scroll)(?: back)?(?: all the way)?(?: up)? to the (?:very )?top(?: of (?:the|this) page)?"#, .top),
        (#"(?:go|scroll)(?: all the way)?(?: down)? to the (?:very )?bottom(?: of (?:the|this) page)?"#, .bottom),
        (#"zoom in"#, .bigger), (#"zoom out"#, .smaller),
        (#"undo(?: (?:that|this|it))?"#, .undo), (#"redo(?: (?:that|this|it))?"#, .redo),
        (#"copy(?: (?:this|it|the selection|the selected text|the text))?"#, .copy), (#"paste(?: (?:that|this|it))?(?: (?:here|in here))?"#, .paste),
        (#"select (?:all|everything)(?: of (?:it|this))?"#, .all), (#"save(?: (?:this|the|my) (?:file|document|page|project))?"#, .save),
    ]
    /// Also something people just say to each other, so these need the right place.
    private static let chatty: Set<Move> = [.back, .forward]

    /// Every order in what was said, or nil if it's words to type.
    static func read(_ said: String, _ around: Around) -> [Order]? {
        let words = clean(Phrase.replace(#"(?:^|,? )(?:u[hm]+|uhm|hmm+|er+)\b[,.…]*(?= |$)"#, in: said) { _ in "" })
        guard !words.isEmpty, words.count < 300, !continues(around.before) else { return nil }
        if let one = single(words, around) { return [one] }
        if let both = headed(words, around) { return both }
        guard words.count < 110 else { return nil }
        // "Go to Chrome and open a new tab."
        let parts = Phrase.replace(#",? (?:and then|and|then) |[.,;] (?:and then |and |then )?"#, in: words) { _ in "\n" }.split(separator: "\n").map(String.init)
        guard (2...3).contains(parts.count) else { return nil }
        let all = parts.compactMap { single($0, around) }
        // Sending something in the middle of a list of steps is how instructions sound.
        return all.count == parts.count && !all.contains(.move(.enter)) ? all : nil
    }

    /// "Open Chrome and search for salt and pepper." The last part takes everything after it, with its own "and"s.
    private static func headed(_ words: String, _ around: Around) -> [Order]? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:[.,;]? (?:and then|and|then) |[.,;] )(?=(?:(?:please|also|then) )?(search|google|look up|look for|remind me|set a reminder|play|type)\b)"#, options: .caseInsensitive),
              let hit = regex.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)), let cut = Range(hit.range, in: words) else { return nil }
        let head = String(words[..<cut.lowerBound]), tail = clean(String(words[cut.upperBound...]))
        guard var first = single(head, around).map({ [$0] }) ?? read(head, around), !first.contains(.move(.enter)), first.count < 4 else { return nil }
        var around = around
        (around.justDid, around.before) = (true, nil)
        if case .site? = first.last { around.isBrowser = true }
        guard let last = single(tail, around) else { return nil }
        // "Go to YouTube and search for cats" is one search on YouTube.
        if case .search(let what, nil) = last {
            var name: String?
            if case .site(let address)? = first.last { name = Sites.name(of: address) } else if case .open(let app)? = first.last { name = Sites.searchable(app.name == "Music" ? "apple music" : app.name) }
            if let name, name != "google" { first[first.count - 1] = .search(what, on: name); return first }
        }
        return first + [last]
    }

    static func clean(_ said: String) -> String {
        var s = said.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?;:\"“”")))
        s = Phrase.replace(#"\s+"#, in: s) { _ in " " }
        return Phrase.replace("^" + polite, in: s) { _ in "" }.trimmingCharacters(in: .whitespaces)
    }

    /// The cursor is in the middle of a sentence that these words finish: "Can you please … open Chrome".
    private static func continues(_ before: String?) -> Bool {
        guard let before else { return false }
        return Phrase.matches(#"(?:,|\b(?:to|the|a|an|and|or|please|you|i|we|they|then|but|of|in|on|my|your|this|that|is|are|can|will|should)|['’](?:ll|d|re|ve))[ \t]*$"#, before)
    }

    static func single(_ words: String, _ around: Around) -> Order? {
        func whole(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: "^(?:" + pattern + ")" + after + "$", options: .caseInsensitive), let m = regex.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) else { return nil }
            return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: words).map { String(words[$0]) } ?? "" }
        }
        // The person's own words come before everything else.
        if let mine = command(words, around.commands) { return .custom(mine) }
        for (pattern, move) in moves where whole(pattern) != nil {
            if chatty.contains(move), !around.isBrowser { return nil }
            // "Send it" as the first thing in an empty box is an answer to somebody.
            if move == .enter, around.before == "", !around.hasDraft, !Phrase.matches(#"\b(enter|return)\b"#, words) { return nil }
            // "Old tab" is selected: "new tab" takes its place.
            if around.hasSelection, ![.copy, .paste, .all, .undo, .redo, .save].contains(move), Phrase.words(words).count < 3 { return nil }
            return .move(move)
        }
        let numbers = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "last": 0, "one": 1, "two": 2, "to": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8]
        if let m = whole("(?:" + goTo + #" )?(?:the )?(first|second|third|fourth|fifth|sixth|seventh|eighth|last) tab"#), words.lowercased().hasPrefix("the ") == false { return .tabNumber(numbers[m[1].lowercased()] ?? 1) }
        if let m = whole("(?:" + goTo + " )tab (?:number )?(\\w+)"), let n = Int(m[1]) ?? numbers[m[1].lowercased()], (0...8).contains(n) { return .tabNumber(n) }
        // "Go to my new tab" is the one that's already there.
        if whole(goTo + #" (?:(?:the|that|my) )?(?:new|empty|blank) tab(?: (?:that )?i (?:just )?(?:opened|made|have open|had open|have))?"#) != nil { return .tab(newTab) }
        if let m = whole(goTo + #" (?:the|that|my) tab (?:about|with|for|on|called|named|that says|that has|where)(?: the| my| a)? (.{2,60}?)(?: (?:on it|in it|open))?"#), !Phrase.matches(#",| and | then "#, m[1]) { return .tab(m[1]) }
        if let m = whole(goTo + #" (?:the |that |my )?(.{2,50}?) tab"#), !Phrase.matches(#",| and | then "#, m[1]), !Phrase.matches(#"^(?:a|an|new|another|other|next|previous|this|the)$"#, m[1]) { return .tab(m[1]) }
        if let m = whole(#"(open|go to|pull up|take me to)(?: up)? ((?:https?://)?[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:com|org|net|io|dev|edu|gov|app|co|ai|me|tv)(?:/\S*)?)"#) {
            // In a message, "go to example.com" tells somebody else where to go.
            return m[1].lowercased() == "go to" && around.before != nil && !around.isBrowser ? nil : .site(m[2].lowercased())
        }
        if let order = assist(words, around, whole) { return order }
        if around.justDid, let m = whole(#"type(?: in| out)? (.+)"#), regrets(words) == nil { return .type(m[1]) }
        if whole(#"quit(?: (?:this|the)(?: app)?| it)"#) != nil, !around.hasSelection { return .quit(nil) }
        if let m = whole(#"(?:quit|close|exit|kill|shut down)(?: out of)? (?:the )?(.{2,30}?)(?: app)?"#), let app = app(m[1], around.apps) { return .quit(app) }
        if let m = whole("(?:launch|start(?: up)?|" + goTo + #") (?:the |my )?(.{2,30}?)(?: app| application)?"#) {
            // "Show me the notes" and "find messages" are about the things, not the apps.
            if Phrase.matches(#"^(?:show|find|start) "#, words), !Phrase.matches(#" app"#, words) { return nil }
            if let app = app(m[1], around.apps) { return .open(app) }
        }
        if let m = whole(#"(open(?: up)?|go to|pull up|take me to|bring up) (.{2,30}?)(?: website| site| page)?"#), let address = Sites.address(m[2]) {
            return m[1].lowercased() == "go to" && around.before?.isEmpty == false && !around.isBrowser ? nil : .site(address)
        }
        return nil
    }

    private static let nicknames = ["nodes": "notes", "note": "notes", "chrome": "google chrome", "vscode": "visual studio code", "code": "visual studio code", "vs code": "visual studio code", "settings": "system settings", "system preferences": "system settings", "preferences": "system settings", "word": "microsoft word", "excel": "microsoft excel", "powerpoint": "microsoft powerpoint", "teams": "microsoft teams", "outlook": "microsoft outlook", "edge": "microsoft edge", "zoom": "zoom.us", "resolve": "davinci resolve", "whats app": "whatsapp", "i messages": "messages", "imessage": "messages", "imessages": "messages", "one password": "1password", "email": "mail", "my email": "mail", "firefox": "firefox", "brave": "brave browser", "discord": "discord", "notion": "notion", "slack": "slack", "the app store": "app store"]

    static func app(_ said: String, _ apps: [App]) -> App? {
        let said = said.lowercased(), bare = Phrase.bare(said)
        guard bare.count > 1 else { return nil }
        if let hit = apps.first(where: { Phrase.bare($0.name) == bare }) { return hit }
        if let full = nicknames[said], let hit = apps.first(where: { Phrase.bare($0.name) == Phrase.bare(full) }) { return hit }
        // Heard slightly wrong, like "Spotifi". Real words don't count: "the paces" isn't Pages.
        guard bare.count > 4, said.split(separator: " ").allSatisfy({ Rules.isUnknown(String($0).capitalized) }) else { return nil }
        return apps.first { Rules.sound(Phrase.bare($0.name)) == Rules.sound(bare) }
    }

    // MARK: Taking it back

    enum Regret: Equatable { case type, undo }
    private static let sigh = #"(?:(?:no+|nope|nah|wait|oh|oops|sorry|stop|hey|ugh|not that|i mean|i meant|actually|please|just|you can|can you|could you),? ?)*"#

    /// "No no, type it", right after something was done instead of typed.
    static func regrets(_ said: String) -> Regret? {
        let words = Phrase.replace(#"[.,!?;:]+"#, in: said) { _ in "" }.trimmingCharacters(in: .whitespaces), it = #"(?:it|that|this|those words|the words|what i said)(?: out)?"#
        if Phrase.matches("^" + sigh + "(?:(?:i (?:wanted|want|meant) (?:you )?to )?(?:type|write)(?: out)? " + it + "|i (?:wanted|want) " + it + " typed(?: out)?)(?: instead| please| down)*$", words) { return .type }
        // "Type it" gets heard as all kinds of things.
        if Phrase.matches(#"^(?:(?:no+|nope|wait),? )+(?:just )?(?:target|tiger|typed it|tied it|tight it|tap it|tape it|typing|typo it|type)$|^no,? no,? t[aiy][a-z]{0,2}[gkptd][a-z]{0,3}(?: it)?$"#, words) { return .type }
        return Phrase.matches("^" + sigh + "(?:undo|take back|cancel) " + it + "$|^" + sigh + "take that back$", words) ? .undo : nil
    }

    /// Could be the start of that.
    static func soundsSorry(_ said: String) -> Bool { Phrase.matches(#"^\W*(?:(?:no+|nope|wait|oops|stop|not that|type|i meant|i wanted)\W*)+$"#, said) }

    /// Stopped in the middle: "go to the…"
    static func isCutOff(_ said: String) -> Bool { Phrase.matches(#"\b(?:to|the|a|an|my|and|about|with|of|for|in|on|that|this|open|close|switch|go|find|called|named|from|search|click|google|type)\W*$"#, said) }

    // MARK: Asking the model

    /// Short, and about something on the computer, but not said in a way `read` knows.
    static func isUnclear(_ said: String, _ around: Around) -> Bool {
        let words = clean(said), count = Phrase.words(words).count
        guard (2...11).contains(count), !around.hasSelection, !continues(around.before), !Phrase.matches(#"[.!?] \S| and |\b(?:when|if|before|after|until|later|tonight|tomorrow|because|so that you)\b"#, words) else { return false }
        guard Phrase.matches(#"^(?:open|close|exit|leave|get|go|switch|take|bring|pull|show|jump|make|start|launch|quit|kill|put|turn|move|find|x|scroll|shut|undo|reopen|return|head|refresh|reload|minimize|maximize|expand|shrink|hide)\b"#, words) else { return false }
        if Phrase.matches(#"\b(tabs?|windows?|page|web ?page|site|website|screen|browser|app)\b"#, words) { return true }
        return Phrase.words(words).contains { app(String($0).trimmingCharacters(in: .punctuationCharacters), around.apps) != nil && !["home", "code", "word", "find", "zoom"].contains(Phrase.bare($0)) }
    }

    private static let mark = "[An order for this computer, or words to type?]\n"
    private static let shots: [(String, String)] = [
        ("Close out of this thing I have open in the tab.", "close this tab"), ("Open the window, it's hot in here.", "type"), ("Get me back to the page I was just on.", "go back"),
        ("Pull Spotify up for me on the screen.", "open Spotify"), ("Leave the page blank for now.", "type"), ("Make the window take up the whole screen.", "full screen"),
        ("Go to the second page of the packet.", "type"), ("Find me the tab where I was reading about whales.", "go to the tab about whales"), ("Show Dad the website when he's home.", "type"),
        ("Put this window away.", "minimize this window"), ("Close the tab at the restaurant.", "type"), ("Have this window fill the entire screen.", "full screen"), ("Open Safari and tell me if it works for you.", "type"), ("Bring that tab I closed back.", "reopen the last tab"),
    ].map { (mark + $0.0, $0.1) }

    /// The model only picks an order that `read` knows, so it can't make anything else happen.
    static func ask(_ said: String, _ around: Around, _ r: CleanRules) async -> [Order]? {
        guard let answer = try? await Thinker.shared.ask(Cleaner.prompt(r, more: shots) + [["role": "user", "content": mark + said]], longest: 24) else { return nil }
        guard Phrase.bare(answer) != "type", Phrase.words(answer).count <= 10 else { return nil }
        var around = around
        around.before = nil
        guard let found = read(answer, around), found.count == 1, found != [.move(.enter)] else { return nil }
        // Only what it was shown. A search or a sum has to come from the person's own words.
        switch found[0] {
        case .move, .open, .site, .tab, .tabNumber: return found
        default: return nil
        }
    }

    private static let sendMark = "[Is the end an order to send it, or part of the message?]\n"
    private static let sendShots: [(String, String)] = [
        ("I'll be there at six. Send it.", "order"), ("The draft looks great. Send it.", "message"), ("Thanks for dinner, it was so good, send it.", "order"), ("If Kim says yes to the photo, send it.", "message"),
        ("Okay, sounds good enter", "order"), ("Leaving in five minutes, enter.", "order"), ("Knock on the door, then enter.", "message"), ("Can you pick me up? Send.", "order"), ("Finish the slides tonight. Send this.", "message"),
        ("Happy birthday, Theo. Send this.", "order"), ("You can use the side door to enter", "message"), ("Do you want pizza or tacos? Enter.", "order"), ("Your letter reads really well. Send it.", "message"),
    ].map { (sendMark + $0.0, $0.1) }

    static func endsWithSending(_ said: String, _ r: CleanRules) async -> Bool {
        let end = Phrase.words(said).suffix(45).joined(separator: " ")
        return (try? await Thinker.shared.ask(Cleaner.prompt(r, more: sendShots) + [["role": "user", "content": sendMark + end]], longest: 6)).map(Phrase.bare) == "order"
    }
}
