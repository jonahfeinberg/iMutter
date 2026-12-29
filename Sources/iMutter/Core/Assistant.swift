import Foundation

/// A phrase the person made up, and everything it does.
struct Command: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case app = "Open an app", site = "Open a website", order = "Say a command", shortcut = "Run a Shortcut" }
    struct Step: Codable, Identifiable, Hashable, Sendable {
        var id = UUID()
        var kind: Kind
        /// Where the app is, a web address, words iMutter knows, or the name of a Shortcut.
        var what = ""
    }
    var id = UUID()
    var say = ""
    var steps: [Step] = []
    var isReady: Bool { Phrase.bare(say).count > 1 && steps.contains { !$0.what.trimmingCharacters(in: .whitespaces).isEmpty } }

    /// A website that can really be opened. Files and other apps' links can't.
    static func address(_ typed: String) -> URL? {
        let s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(" ") else { return nil }
        guard let url = URL(string: s.contains("://") ? s : "https://" + s), ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host(), host.contains(".") || host == "localhost" else { return nil }
        return url
    }
}

/// The part of the assistant that isn't about windows and tabs.
extension Order {
    enum Media: String, CaseIterable, Sendable { case pause = "Paused", play = "Playing", next = "Next song", last = "Previous song", nextVideo = "Next video", lastVideo = "Previous video", nextEpisode = "Next episode", lastEpisode = "Previous episode", louder = "Turned it up", quieter = "Turned it down", mute = "Muted", unmute = "Unmuted"
        /// 1 for going on, -1 for going back.
        var step: Int { switch self { case .next, .nextVideo, .nextEpisode: 1; case .last, .lastVideo, .lastEpisode: -1; default: 0 } }
        var isWatched: Bool { [.nextVideo, .lastVideo, .nextEpisode, .lastEpisode].contains(self) }
    }

    private static let mediaWays: [(String, Media, isBare: Bool)] = [
        (#"(?:pause|stop)(?: (?:the|this|my))? (?:music|song|video|playback|podcast|audio|track|movie)|pause it|stop playing(?: (?:the )?music)?"#, .pause, false),
        (#"pause"#, .pause, true),
        (#"(?:play|resume|unpause|continue|start|keep playing)(?: (?:the|this|my|some))? (?:music|song|video|playback|podcast|audio|track|movie)|(?:unpause|resume)(?: it)?|press play|hit play"#, .play, false),
        (#"play(?: it)?|keep playing"#, .play, true),
        (#"(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) (?:the |my )?next (?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)|(?:skip|swipe past|scroll past) (?:past )?(?:(?:this|the|that) )?(?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)|next video"#, .nextVideo, false),
        (#"(?:(?:go|skip|jump|move|switch|change|scroll|take me)(?: back| up)? to|play|put on|show(?: me)?|watch) (?:the |my )?(?:previous|last) (?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)(?: again)?|(?:go )?back (?:a|one) (?:(?:youtube|tiktok) )?(?:video|vid|clip|short|reel|tiktok)|previous video"#, .lastVideo, false),
        (#"(?:(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) )?(?:the |my )?next episode|skip (?:(?:this|the|that) )?episode"#, .nextEpisode, false),
        (#"(?:(?:(?:go|skip|jump|move|switch|change|scroll|take me)(?: back| up)? to|play|put on|show(?: me)?|watch) )?(?:the |my )?(?:previous|last) episode"#, .lastEpisode, false),
        (#"(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) (?:the |my )?next"#, .next, true),
        (#"(?:(?:go|skip|jump|move|switch|change|scroll|take me)(?: back| up)? to|play|put on|show(?: me)?|watch) (?:the )?previous(?: one)?|previous"#, .last, true),
        (#"(?:(?:(?:go|skip|jump|move|switch|change|advance|scroll|take me)(?: ahead| on| over| forward| down)? to|play|put on|show(?: me)?|start|watch) )?(?:the )?next (?:song|track|one)|skip (?:this|the|that) (?:song|track|one)|skip (?:song|track)|skip to the next(?: (?:song|track|one))?"#, .next, false),
        (#"skip(?: (?:it|this|that))?|next"#, .next, true),
        (#"(?:(?:play|go(?: back)? to|skip(?: back)? to) )?(?:the )?(?:previous|last) (?:song|track)(?: again)?|(?:go )?back (?:a|one) (?:song|track)|play (?:that|the last one) again"#, .last, false),
        (#"(?:turn|crank) (?:it|(?:the |my )?(?:volume|music|sound|song)) up|turn up (?:the |my )?(?:volume|music|sound|song)|volume up|(?:raise|increase) the volume|make it louder|louder"#, .louder, false),
        (#"turn (?:it|(?:the |my )?(?:volume|music|sound|song)) down|turn down (?:the |my )?(?:volume|music|sound|song)|volume down|(?:lower|decrease|reduce) the volume|make it quieter|quieter|softer"#, .quieter, false),
        (#"mute(?: (?:it|this|the (?:sound|volume|music|computer|video)|my (?:mac|computer)))?|turn (?:the )?(?:sound|volume) off|turn off the sound"#, .mute, false),
        (#"unmute(?: (?:it|this|the (?:sound|volume|music|computer|video)|my (?:mac|computer)))?|turn (?:the )?(?:sound|volume) (?:back )?on|turn (?:back )?on the sound"#, .unmute, false),
    ]

    /// "Transcribe the video I'm currently watching", "get a transcript of what's on my screen".
    private static let watched: String = {
        let ask = #"(?:transcribed?|(?:get|make|give|write)(?: me)? (?:the|a) (?:transcript|transcription|text) (?:of|from|for))"#
        let thing = #"(?:the|this|that|my)(?: \w+){0,2} (?:video|page|podcast|tab|link|clip|audio|recording|episode|movie|show|lecture|talk|lesson|reel|tiktok|stream|thing)"#
        let now = #"(?: (?:right now|at the moment|currently|now))?"#, place = #"(?: (?:on|in|up on) (?:my |the |this )?(?:screen|browser|tab|window|computer|mac|youtube|chrome|safari|quicktime))?"#
        let seen = #"(?:i['’]?m|i am|i have|i['’]ve got|we['’]re|we are)(?: currently| just| already)?(?: (?:watching|viewing|playing|listening to|looking at|seeing|on|open|up))+"#
        let shown = #"(?:(?:that|which)(?: is|['’]s) |is |['’]s )?(?:currently |already )?(?:playing|open|up|showing)"#
        let where_ = #"(?:on|in) (?:my |the |this )?(?:screen|browser|tab|window|computer|mac|youtube|chrome|safari|quicktime)"#
        return ask + " (?:" + thing + "(?: (?:(?:that |which )?" + seen + "|" + shown + "|" + where_ + "))|what(?:ever)?(?: " + seen + #"| ?(?:['’]s|is) (?:"# + shown + "|" + where_ + "))|" + thing + ")" + now + place + now
    }()

    /// Sums, timers, reminders, music, clicking, searching and the person's own commands.
    static func assist(_ words: String, _ around: Around, _ whole: (String) -> [String]?) -> Order? {
        if let mine = command(words, around.commands) { return .custom(mine) }
        if let sum = Sum.read(words, last: around.last, isFresh: around.isLastFresh) { return .sum(sum) }
        if around.last != nil, whole(#"(?:type|write|put|insert|paste)(?: (?:in|out|down))? (?:the|that) (?:answer|result|number|total)(?: (?:here|in|down))?"#) != nil { return .typeAnswer }
        if let timer = timer(words, around, whole) { return timer }
        if let reminder = reminder(words, around) { return reminder }
        for (pattern, media, isBare) in mediaWays where whole(pattern) != nil {
            // "Next" and "play" by themselves need something to be about.
            if isBare, !around.hasMusic || around.hasSelection { return nil }
            return .media(media)
        }
        if let m = whole(#"(?:set|turn|put|change|make)(?: (?:the|my))? (?:volume|sound)(?: (?:up|down))? (?:to|at) (.+?)"#) ?? whole(#"volume (?:to |at )?(\S+(?: percent)?)"#) {
            let level = m[1].lowercased(), named = ["max": 100.0, "maximum": 100, "full": 100, "half": 50, "zero": 0, "minimum": 0][level]
            let n = named ?? Double(Sum.digits(level).replacingOccurrences(of: #"\s*(?:%|percent)$"#, with: "", options: .regularExpression))
            if let n, (0...100).contains(n) { return .volume(n / 100) }
        }
        if around.isTranscribing, whole(#"(?:stop|cancel|end|quit)(?: the)? (?:transcribing(?: (?:it|this|that|the \w+))?|transcription|transcript|transcribe)"#) != nil { return .stopTranscribing }
        if whole(#"(?:transcribe|get (?:me )?(?:the|a) (?:transcript|text) (?:of|from|for)) (?:this|the|that)(?: \w+)? ?(?:video|page|podcast|tab|link|clip|audio|recording)?|transcribe (?:this|it)"#) != nil || whole(watched) != nil { return .transcribe }
        if let search = search(words, around, whole) { return search }
        if let m = whole(#"(?:click|tap|press|push|select|choose)(?: on)? (?:the |that |this )?(?:button |link |tab )?(?:that says |called |labeled |named )?(.{1,60}?)"#), !around.hasSelection {
            let name = m[1].trimmingCharacters(in: .whitespaces), verb = words.lowercased()
            // "Press the issue" and "choose wisely" are just talk, so those have to name what kind of thing it is.
            if Phrase.matches("^(?:click|tap)", verb) || Phrase.matches(#" (?:button|link|tab|checkbox|box|menu|icon|option)$"#, name) || Phrase.matches(#" (?:button|link|tab)(?: that says| called| labeled| named)? "#, verb), !Phrase.matches(#"^(?:i|you|we|he|she|they) \w|^(?:here|there|it|this|that|on|away|through|around|bait|below|above)$|,| and | then |\b(?:below|above|to|if|when|in my|in the)\b"#, name) { return .click(name) }
        }
        return nil
    }

    // MARK: One click

    /// A button named by what it does, for what's on the screen.
    struct Press: Equatable, Sendable {
        /// Everything that was said, without the small words around it.
        var said: String
        /// What the button may be called, the best name first.
        var ways: [String] = []
        /// What it's about, like the timer.
        var about: [String] = []
        /// For switches: on or off.
        var turns: Bool?
        /// There's no box to type in, so these words can't be meant for one.
        var isFree = false
    }

    /// "Press liked videos", "open history", "hit add to queue": the name of something that may be on the screen. The screen decides if it's an order.
    static func named(_ words: String, _ around: Around) -> (name: String, isPress: Bool)? {
        let said = Phrase.replace(after + "$", in: clean(words)) { _ in "" }
        guard !around.hasSelection, Phrase.words(said).count <= 10, let regex = try? NSRegularExpression(pattern: #"^(?:(click|tap|press|push|hit)|select|choose|pick|open(?: up)?|go(?: over)? to|show(?: me)?|take me to|play|watch|check)(?: on)? (?:(?:the|that|this|my) )?(.{2,60})$"#, options: .caseInsensitive),
              let m = regex.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)), let at = Range(m.range(at: 2), in: said) else { return nil }
        let name = String(said[at]).trimmingCharacters(in: .whitespaces), isPress = m.range(at: 1).location != NSNotFound
        // Words with a "when" or a "you" in them are for somebody else.
        guard !Phrase.matches(#"[,.?!;]|\b(?:i|you|we|he|she|they|if|when|because|until|before|after|tomorrow|tonight|yesterday)\b|^(?:here|there|it|this|that|on|away|through|around|out|up|down|one)$|^(?:me|him|her|them|us)\b"#, name) else { return nil }
        return (name, isPress)
    }

    /// "Like this video", "save it for later": no "press", but there's nowhere to type either, so it may be about the screen.
    static func wanted(_ words: String, _ around: Around) -> (name: String, isAction: Bool)? {
        let said = Phrase.replace(after + "$", in: clean(words)) { _ in "" }
        guard around.before == nil, !around.isChat, !around.hasSelection, (1...8).contains(Phrase.words(said).count), !Phrase.matches(#"[,.?!;]|\b(?:i|you|we|he|she|they|if|when|because|until|before|after|and|tomorrow|tonight|yesterday)\b"#, said) else { return nil }
        return (said, Phrase.matches(#"^(?:like|unlike|dislike|save|share|follow|open|show|hide|expand|collapse|see|view|play|watch|add|mute|unmute|make|change|switch|turn|filter|sort|zoom|star|favorite|bookmark|pin|start|stop|new|create|rotate|flip|align|insert|export|print|draw|undo|redo|swap|reverse|enable|disable|enter|exit|log in|sign in|take a)\b"#, said))
    }

    private static let ways: [String: [String]] = [
        "start": ["start", "begin", "play", "go", "run", "resume"], "begin": ["begin", "start", "play", "go"], "run": ["run", "start", "play"], "stop": ["stop", "end", "finish", "pause"], "end": ["end", "stop", "finish"], "finish": ["finish", "done", "end"],
        "pause": ["pause", "hold", "stop"], "resume": ["resume", "continue", "unpause", "play", "start"], "continue": ["continue", "resume", "next"], "unpause": ["resume", "unpause", "play", "continue"], "reset": ["reset", "restart", "clear"], "restart": ["restart", "reset", "replay", "start over"], "replay": ["replay", "play again", "restart"],
        "skip": ["skip", "next"], "next": ["next", "continue", "skip"], "previous": ["previous", "back", "prev"], "join": ["join", "join now"], "shuffle": ["shuffle"], "roll": ["roll"], "spin": ["spin"], "flip": ["flip"], "record": ["record", "start recording"], "refresh": ["refresh", "reload"], "sign in": ["sign in", "log in", "login"], "log in": ["log in", "sign in", "login"],
        // These only count with their whole name.
        "open": [], "show": [], "hide": [], "expand": [], "collapse": [], "close": [], "add": [], "create": [], "view": [], "try": [], "check": [], "edit": [], "learn": [], "see": [], "get": [], "take": [],
    ]

    /// Short, and starts with what a button does. Whether there is one is for the screen to say.
    static func press(_ words: String, _ around: Around, isSmallBox: Bool = false) -> Press? {
        let isEmpty = around.before?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        // Where something is being written, these are just words.
        guard !around.isChat, !around.hasSelection, isEmpty || isSmallBox else { return nil }
        let said = Phrase.replace(after + "$", in: clean(words)) { _ in "" }.lowercased(), count = Phrase.words(said).count
        guard (1...6).contains(count), !Phrase.matches(#"[,.?!;:]|\b(?:i|you|we|he|she|they|if|when|because|and|but|to|until|before|after|tomorrow|tonight|today|yesterday|off with|with)\b"#, said) else { return nil }
        func rest(_ s: String) -> [String] { Phrase.words(s).map { String($0) }.filter { !["the", "a", "an", "my", "this", "that", "it", "on", "of", "up", "button", "whole", "one"].contains($0) } }
        for (starts, on) in [(["turn on ", "switch on ", "enable "], true), (["turn off ", "switch off ", "disable "], false)] {
            if let start = starts.first(where: said.hasPrefix) { let about = rest(String(said.dropFirst(start.count))); return about.isEmpty ? nil : Press(said: said, about: about, turns: on, isFree: around.before == nil) }
        }
        if let m = said.range(of: #"^turn (?:the |my )?.+ (?:on|off)$"#, options: .regularExpression), m.lowerBound == said.startIndex { let about = rest(Phrase.replace(#"^turn | (?:on|off)$"#, in: said) { _ in "" }); return about.isEmpty ? nil : Press(said: said, about: about, turns: said.hasSuffix(" on"), isFree: around.before == nil) }
        guard let verb = ways.keys.filter({ said == $0 || said.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return nil }
        let about = rest(String(said.dropFirst(verb.count)))
        // One word alone could be anything, unless there's nothing to type in.
        if about.isEmpty, around.before != nil { return nil }
        return Press(said: said, ways: ways[verb] ?? [], about: about, isFree: around.before == nil)
    }

    // MARK: Own commands

    static func command(_ words: String, _ all: [Command]) -> Command? {
        guard !all.isEmpty else { return nil }
        func plain(_ s: String) -> String { Phrase.bare(Sum.digits(Phrase.replace(#"^(?:(?:okay|ok|hey|please|it['’]?s|run|start|do|begin|time for)\b,? )+"#, in: s) { _ in "" })) }
        let ready = all.filter(\.isReady), said = Phrase.bare(words), short = plain(words)
        if let hit = ready.first(where: { Phrase.bare($0.say) == said || (short.count > 1 && plain($0.say) == short) }) { return hit }
        // Heard slightly wrong.
        return ready.first { let want = Phrase.bare($0.say); return want.count > 6 && want.prefix(1) == said.prefix(1) && Phrase.distance(want, said) <= (want.count > 11 ? 2 : 1) }
    }

    // MARK: Timers

    private static func timer(_ words: String, _ around: Around, _ whole: (String) -> [String]?) -> Order? {
        let said = Sum.digits(words)
        if Phrase.matches(#"\b(?:timer|alarm)\b"#, said) || around.hasTimer || around.hasRung {
            if whole(#"(?:stop|cancel|end|turn off|shut off|clear|delete|kill|dismiss|silence|get rid of)(?: (?:the|my|all|all the|all my|that|this))?(?: \w+)? (?:timers?|alarms?)"#) != nil { return .stopTimer }
            if around.hasRung, whole(#"(?:(?:(?:ok|okay|alright|all right),? )?stop|be quiet|quiet|shut up|stop (?:it|that|ringing|beeping)|turn it off)"#) != nil { return .stopTimer }
            if whole(#"(?:how (?:much|many)(?: more)? (?:time|minutes|longer)(?: is| are| do i have)?(?: left| remaining)?(?: (?:on|in|for) (?:the|my)(?: \w+)? timer)?|how much longer|how long(?: is)? left(?: on (?:the|my) timer)?|(?:check|show me|show|what['’]?s(?: left on)?|how['’]?s) (?:the|my)(?: \w+)? timer)"#) != nil { return .timeLeft }
        }
        let text = said.lowercased(), time = When.length
        guard Phrase.matches(#"\b(?:timer|alarm|wake me)\b"#, text) else { return nil }
        func parts(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: "^(?:" + pattern + #")(?:,? (?:please|now|for me|thanks|thank you))*$"#), let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
        let start = #"(?:(?:set|start|make|create|add|put on|give me|do|i need)(?: up)? )?(?:(?:a|an|another|my|the) )?"#
        // Counted groups inside `length` move around, so the pieces are cut out by hand.
        if parts(start + #"(?:[a-z]+ )?timer,? (?:for|of|to)? ?"# + time + #"(?: (?:for|called|named|to) .{2,40})?"#) != nil || parts(start + time + #"(?: long)? (?:[a-z]+ )?timer(?: (?:for|called|named|to) .{2,40})?"#) != nil {
            guard let hit = text.range(of: time, options: .regularExpression), let seconds = When.seconds(String(text[hit])) else { return nil }
            var label = ""
            if let m = text.range(of: #"(?<=[ ^])[a-z]+(?= timer)"#, options: .regularExpression), !["a", "an", "another", "my", "the", "minute", "minutes", "hour", "hours", "second", "seconds", "long", "half", "quarter", "new", "quick"].contains(String(text[m])) { label = String(text[m]) }
            let end = text[hit.upperBound...]
            if let m = end.range(of: #"(?:for|called|named|to) (?:the |my )?(.+)$"#, options: .regularExpression) { label = Phrase.replace(#"^(?:for|called|named|to) (?:the |my )?|(?:,? (?:please|me|now|thanks))+$"#, in: String(end[m])) { _ in "" } }
            return .timer(seconds: seconds, label: label.prefix(1).uppercased() + label.dropFirst())
        }
        if parts(#"(?:(?:set|make|create|add) )?(?:(?:a|an|my|the) )?alarm (?:for|at|to) .{1,40}|wake me(?: up)? (?:at|in|tomorrow) ?.{0,40}"#) != nil, let found = When.find(in: text.replacingOccurrences(of: "alarm for", with: "alarm at") + (text.hasPrefix("wake") && !Phrase.matches(#"\b[ap]\.?m\b|\b(?:morning|afternoon|evening|noon|night|in)\b"#, text) ? " in the morning" : ""), now: around.now), found.hasTime {
            let left = found.date.timeIntervalSince(around.now)
            return left > 0 ? .timer(seconds: left, label: "Alarm") : nil
        }
        return nil
    }

    // MARK: Reminders

    private static let reminderStart = #"^(?:remind me|(?:set|make|create|add)(?: up)? (?:a |me a |another )?reminder|don['’]t let me forget)\b,? ?"#

    private static func reminder(_ words: String, _ around: Around) -> Order? {
        guard let start = words.range(of: reminderStart, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let rest = String(words[start.upperBound...]), found = When.find(in: rest, now: around.now)
        // "Remind me who that is" is a question for somebody.
        guard rest.isEmpty || Phrase.matches(#"^(?:to|about|that|for|at|in|on|by|tomorrow|tonight|today|this|next|later)\b"#, rest) || Phrase.matches(#"^(?:sun|mon|tues|wednes|thurs|fri|satur)day"#, rest) else { return nil }
        // In a chat, "remind me to bring your jacket" is for the other person. With a time, it's more likely for iMutter.
        if around.isChat, found == nil { return nil }
        if let found, found.date <= around.now, found.hasTime { return nil }
        var about = found?.rest ?? rest
        about = Phrase.replace(#"^(?:(?:,|to|about|that|for|and) )+|(?:,? (?:please|thanks|thank you|at|on|by))+$"#, in: about) { _ in "" }.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ",.")))
        if ["to", "about", "that", "for", "in", "at", "on"].contains(about.lowercased()) { about = "" }
        return .remind(about.prefix(1).uppercased() + about.dropFirst(), at: found?.date, hasTime: found?.hasTime ?? false)
    }

    // MARK: Searching

    private static func search(_ words: String, _ around: Around, _ whole: (String) -> [String]?) -> Order? {
        func made(_ what: String, _ on: String?) -> Order {
            .search(Phrase.replace(#"^(?:for|up) |(?:,? (?:please|for me|thanks|thank you|real quick))+$|^(?:the )?(?:words?|phrase) "#, in: what) { _ in "" }.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters.subtracting(.init(charactersIn: "()#$%&'’")))), on: on)
        }
        let go = "(?:search(?: up| on| in| through)?|look on|look up on|look through|look in|check)"
        // "Search YouTube for cats", "search the web".
        if let m = whole(go + " (" + Sites.names + ")(?:,? (?:for|to find) (.+)|(?: for)?)"), let on = Sites.searchable(m[1]), !m[2].isEmpty || Phrase.matches("^search", words) { return made(m[2], on) }
        // "Look up whales on Wikipedia", "play Thriller on Spotify".
        if let m = whole(#"(?:search(?: up)?(?: for)?|look(?: up| for)|find(?: me)?|google|play)(?: up)? (.+?) (?:on|in|using|with) ("# + Sites.names + ")"), let on = Sites.searchable(m[2]) { return made(m[1], on) }
        if let m = whole(#"(?:search|look)(?: up)?(?: for)? (.+?) online"#) { return made(m[1], "google") }
        // Without a place, it depends on where they are: in a message these are just words.
        guard around.wantsSearch else { return nil }
        if whole(#"search(?: for| up)?|look up|google"#) != nil { return .search("", on: nil) }
        if let m = whole(#"(?:search(?: up)?(?: for)?|look up) (.+)"#), !Phrase.matches(#"^(?:party|engine|bar|history|results?|box|at|to the|and rescue|it$|this$|that$)\b"#, m[1]) { return made(m[1], nil) }
        if let m = whole(#"google (.+)"#), !Phrase.matches(#"^(?:docs?|drive|maps?|classroom|meet|sheets?|slides?|calendar|photos?|chrome|home|pixel|is|was|has|had|does|did|says?|said|and|will|can|doesn['’]t|isn['’]t|it$|that$|this$)\b"#, m[1]) { return made(m[1], "google") }
        return nil
    }

    // MARK: Waiting for the rest

    /// How long to stay quiet before it's clear that nothing more is coming.
    static func patience(_ orders: [Order]) -> Double {
        switch orders.last {
        case .remind(_, let at, _): at == nil ? 2.2 : 1.3
        case .search(let what, _): what.isEmpty ? .infinity : 1.4
        case .type: 1.4
        // "Start the timer" may go on with "for five minutes".
        case .press: 1.2
        default: 0.8
        }
    }

    /// The start of something for the assistant that isn't finished yet. It isn't typed in the meantime.
    static func isBeginning(_ said: String, _ around: Around) -> Bool {
        let words = clean(said)
        if Phrase.matches(#"^(?:(?:set|start) (?:a|an|another|my)(?: \w+){0,2} (?:timer|alarm)|remind me(?: to| about| in| at)?|(?:set|make|add) a reminder|calculate)\b[^.?!]{0,30}$"#, words) { return true }
        return Phrase.matches(#"^(?:what['’]?s|what is|what was|how much is)\b.*\b(?:plus|minus|times|divided|divided by|of|squared|the square root)$"#, words) && Phrase.matches(#"\d|\b(?:that|one|two|three|four|five|six|seven|eight|nine|ten)\b"#, words)
    }
}
