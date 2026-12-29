import Foundation

/// Apps, sites, companies and games, spelled the way they spell themselves. The speech model writes "chat GPT" and "tik tok".
/// The Windows app has the same list in windows/Core/data/brands.txt.
enum Brands {
    /// One on each line, with other ways it gets heard after "=". Spaces in it can be left out or put in, unless it starts with "!".
    /// Only names that can't mean something else. The ones that can are in `mixed`.
    static let list = """
    ChatGPT = chat g p t, chat g.p.t., chat gbt, chat gtp, chat gpd, chat jpt, chad gpt, chachi pt, chatty pt
    GPT
    OpenAI = open a i, open a.i.
    Claude Code = cloud code, clod code, claud code, clawed code
    Anthropic
    Claude = claud
    GitHub Copilot
    Midjourney = mid journey
    DeepSeek
    Ollama = o llama
    Perplexity AI
    ElevenLabs
    NVIDIA = in vidia, envidia, n vidia
    PyTorch = pie torch
    TensorFlow
    YouTube
    YouTube Music
    YouTube Shorts
    TikTok = tick tok, tic tok
    Instagram
    Facebook = face book
    Snapchat = snap chat
    WhatsApp
    !LinkedIn
    !iMessage
    !FaceTime
    Reddit
    Pinterest
    Tumblr
    Quora
    !BeReal
    Duolingo = duo lingo
    Netflix
    Hulu
    Disney
    Disney Plus
    HBO Max
    Crunchyroll = crunchy roll
    Spotify
    SoundCloud
    Bandcamp
    Shazam
    Letterboxd
    Goodreads
    IMDb = i m d b
    Roku
    Chromecast
    Gmail = g mail
    Google Docs
    Google Doc
    Google Drive
    Google Slides
    Google Sheets
    Google Maps
    Google Calendar
    Google Classroom
    Google Meet
    Google Translate
    Google Photos
    Google Chrome
    Google Earth
    Google Play
    Android
    Microsoft
    Microsoft Word
    Microsoft Excel
    Microsoft Teams
    Microsoft Edge
    PowerPoint
    !OneDrive
    !OneNote
    !SharePoint
    !Firefox
    DuckDuckGo
    Wikipedia
    Stack Overflow
    GitHub
    GitLab
    VS Code = v s code
    Visual Studio Code
    Xcode = x code
    JavaScript
    !TypeScript
    Node.js = node js
    Kubernetes
    Linux
    Ubuntu
    MongoDB
    MySQL
    PostgreSQL
    SQLite
    Supabase
    Firebase
    Vercel
    Netlify
    Cloudflare
    Raspberry Pi
    Arduino
    iPhone
    iPad
    iMac
    iPod
    iCloud
    iTunes
    iMovie
    iOS
    macOS
    MacBook
    MacBook Pro
    MacBook Air
    Mac Mini
    AirPods
    AirPod
    AirTag
    !AirDrop
    !AirPlay
    !CarPlay
    Apple Music
    Apple TV
    Apple Pay
    Apple Watch
    Apple Maps
    GarageBand
    Final Cut Pro
    Logic Pro
    App Store
    Photoshop
    Lightroom
    Premiere Pro
    DaVinci Resolve
    CapCut
    Figma
    Canva
    !Dropbox
    Evernote
    Trello
    Asana
    Jira
    Airtable
    Zapier
    Grammarly
    WordPress
    !Squarespace
    Wix
    Webflow
    Shopify
    Etsy
    eBay
    Kickstarter
    GoFundMe
    Patreon
    Substack
    Mailchimp
    HubSpot
    Salesforce
    DocuSign
    TurboTax
    !QuickBooks
    PayPal
    Venmo
    Zelle
    Cash App
    Coinbase
    !Robinhood
    !1Password
    Bitwarden
    NordVPN
    Khan Academy
    Quizlet
    Kahoot
    Blooket
    Gimkit
    Schoology
    Roblox
    Minecraft = mine craft
    Fortnite = fort nite
    Valorant
    Overwatch
    Rocket League
    League of Legends
    Call of Duty
    Grand Theft Auto
    Geometry Dash
    Clash Royale
    Clash of Clans
    Brawl Stars
    Genshin Impact
    Mario Kart
    Nintendo
    Nintendo Switch
    Pokémon = pokemon
    PlayStation
    Xbox = x box
    Unreal Engine
    Walmart
    Costco
    IKEA
    Walgreens
    CVS
    Kroger
    Sephora
    GameStop
    Nordstrom
    TJ Maxx = t j maxx
    Barnes & Noble = barnes and noble
    KFC
    Popeyes
    Panera
    Dunkin' Donuts = dunkin donuts, dunkin' donuts
    Starbucks
    McDonald's = mcdonalds, mcdonald's
    Chick-fil-A = chick fil a, chickfila, chick filet
    Taco Bell
    Burger King
    Trader Joe's = trader joes, trader joe's
    Home Depot
    DoorDash
    Uber
    Uber Eats
    Lyft
    Grubhub
    Instacart
    Airbnb = air b n b, air bnb, air b and b
    Zillow
    FedEx = fed ex
    USPS
    Nike
    Adidas
    Lego
    Tesla
    SpaceX
    Toyota
    Honda
    Hyundai
    Subaru
    Volkswagen
    Porsche
    BMW
    ESPN
    NBA
    NFL
    MLB
    NHL
    BBC
    CNN
    NASA
    """

    /// Names that are also everyday words. Only the words around them can tell: what makes it a name when it comes before, and after.
    private struct Mixed { let name: String; var kind = ""; var before = ""; var after = ""; var not = "" }
    private static let opens = "open(?: up)?|launch|install|download|reinstall|uninstall|delete the app|quit|restart|log(?:ged)? in ?to|sign(?:ed)? in ?to|switch to"
    private static let mixed: [Mixed] = [
        .init(name: "Discord", kind: "the chat app", before: "on|in my|my|our|your|the|in the|via|through|check|join", after: "servers?|channels?|calls?|messages?|accounts?|app|bots?|nitro|groups?|chats?|links?|invites?|usernames?|profile|mods?|dms?|notifications?", not: "between|among|in the|within|and (?:chaos|conflict|strife)"),
        .init(name: "Slack", kind: "the work chat app", before: "on|via|through|check", after: "channels?|messages?|app|workspaces?|huddles?|accounts?|bots?|dms?|notifications?|threads?"),
        .init(name: "Zoom", kind: "the video call app", before: "on|via|over", after: "calls?|meetings?|links?|accounts?|app|backgrounds?"),
        .init(name: "Teams", before: "microsoft|on|via", after: "calls?|meetings?|app", not: "of|that|with|who|and|in|at|for|to|from"),
        .init(name: "Signal", kind: "the texting app", before: "on|via", after: "app|chats?|groups?", not: "strength|from|to|that|and"),
        .init(name: "Telegram", kind: "the texting app", before: "on|via", after: "app|chats?|groups?|channels?|bots?"),
        .init(name: "Messenger", kind: "the texting app", before: "facebook|on|via", after: "app"),
        .init(name: "Twitch", kind: "the streaming site", before: "on|via", after: "streams?|streamers?|chat|channels?|accounts?|app"),
        .init(name: "Steam", kind: "the game store", before: "on", after: "decks?|accounts?|library|sales?|games?|store|wallet|workshop", not: "power|engines?|and|heat|cleaning"),
        .init(name: "Notion", kind: "the notes app", before: "on|in", after: "pages?|docs?|databases?|workspaces?|accounts?|templates?|app", not: "of|that"),
        .init(name: "Target", kind: "the store", before: "at|from|to|go to|going to|went to|run to|by", after: "runs?|gift cards?|stores?|app", not: "audience|date|practice|area|market|heart rate|weight|the|a|an|people|of|list|size|number|price"),
        .init(name: "Apple", kind: "the company", before: "from|at|by|for", after: "stores?|id|accounts?|intelligence|news|card|pencils?|support|silicon|vision pro|users?|products?|employees?", not: "juice|pie|pies|sauce|cider|trees?|picking|slices?|orchards?|cake|crisp|butter|and|or|a day"),
        .init(name: "Chase", kind: "the bank", after: "bank|accounts?|app|cards?|sapphire"),
        .init(name: "Visa", kind: "the credit card company", after: "gift cards?|debit|credit"),
        .init(name: "Subway", kind: "the sandwich place", before: "at|from", after: "sandwich(?:es)?|gift cards?|subs?", not: "stations?|stops?|cars?|lines?|trains?|tracks?|and|to|platform"),
        .init(name: "Word", before: "microsoft", after: "docs?|documents?", not: "of|that|for|to|from"),
        .init(name: "Excel", kind: "the spreadsheet app", before: "microsoft", after: "sheets?|spreadsheets?|files?|formulas?|workbooks?", not: "at|in"),
        .init(name: "Chrome", kind: "the browser", before: "google|on|in", after: "extensions?|tabs?|browser|windows?", not: "plated|finish|wheels|and|trim"),
        .init(name: "Safari", kind: "the browser", after: "tabs?|extensions?|browser|windows?", not: "park|in|to|trip"),
        .init(name: "Kindle", kind: "the e-reader", before: "my|on|amazon", after: "books?|unlimited|app|paperwhite", not: "the|a"),
        // These go by the sentence alone.
        .init(name: "Gap", kind: "the clothes store"),
        .init(name: "Delta", kind: "the airline"),
        .init(name: "Blender", kind: "the 3D modeling program"),
        .init(name: "Unity", kind: "the program for making games"),
        .init(name: "Indeed", kind: "the job site"),
        .init(name: "Canvas", kind: "the school website"),
        .init(name: "Amazon", kind: "the online store"),
        .init(name: "Meta", kind: "the company"),
        .init(name: "Threads", kind: "the social media app"),
        .init(name: "Shell", kind: "the gas station"),
        .init(name: "Square", kind: "the payment company"),
        .init(name: "Stripe", kind: "the payment company"),
        .init(name: "Oracle", kind: "the company"),
        .init(name: "Audible", kind: "the audiobook app"),
        .init(name: "Peacock", kind: "the streaming service"),
        .init(name: "Discover", kind: "the credit card company"),
        .init(name: "Southwest", kind: "the airline"),
        .init(name: "Spirit", kind: "the airline"),
        .init(name: "Cursor", kind: "the coding app"),
        .init(name: "Gemini", kind: "the AI"),
        .init(name: "Copilot", kind: "the AI"),
        .init(name: "Perplexity", kind: "the AI search engine"),
        .init(name: "Obsidian", kind: "the notes app"),
        .init(name: "Sprite", kind: "the drink"),
        .init(name: "Sonic", kind: "the fast food place or game character"),
        .init(name: "Chipotle", kind: "the restaurant"),
        .init(name: "Snap", kind: "the social media app"),
        .init(name: "Alexa", kind: "the voice assistant"),
        .init(name: "Bing", kind: "the search engine"),
        .init(name: "Edge", kind: "the browser"),
        .init(name: "Arc", kind: "the browser"),
        .init(name: "Procreate", kind: "the drawing app"),
        .init(name: "Illustrator", kind: "the Adobe program"),
        .init(name: "Fidelity", kind: "the investment company"),
        .init(name: "Dove", kind: "the soap brand"),
        .init(name: "Tide", kind: "the laundry soap"),
        .init(name: "Marvel", kind: "the superhero company"),
        .init(name: "Prime", kind: "the Amazon service or drink"),
        .init(name: "Ring", kind: "the doorbell camera company"),
        .init(name: "Echo", kind: "the Amazon speaker"),
        .init(name: "LinkedIn", before: "on|my|your|via|update", after: "profiles?|accounts?|posts?|messages?|requests?", not: "the|a|this|that|my|your|our"),
        .init(name: "WhatsApp", before: "on|via|my", after: "messages?|groups?|calls?|chats?", not: "development|design"),
        .init(name: "Best Buy", kind: "the store", before: "at|from|to|to the", after: "gift cards?"),
        .init(name: "Whole Foods", kind: "the store", before: "at|from|to|by"),
        .init(name: "FaceTime", after: "calls?|me|you|him|her|them|us|mom|dad|grandma|grandpa|link|audio", not: "with"),
        .init(name: "Claude", kind: "the AI", before: "ask|asked|asking|tell|told|using|use|hey", after: "opus|sonnet|haiku"),
    ]
    /// What else each can sound like.
    private static let sounds = ["Claude": "claude|cloud|clod|claud|clawed", "WhatsApp": "what['’]s ?app|whats ?app", "Best Buy": "best buy", "Whole Foods": "whole foods", "LinkedIn": "linked ?in", "FaceTime": "face ?time"]

    private static let ends = #"(?=\s*(?:[.,!?;:…]|$)|\s+(?:and|is|was|for me|on my|on the|please|app|again|now|right now|to|then|so|but|when|while|if|or|because|about|for|with|tonight|today|tomorrow|later)\b)"#
    private static let edge = #"(?<![\w@./#’'-])"#, stop = #"(?![\w@]|\.\w|-\w)"#

    private static func pieces(_ name: String) -> [String] {
        var out = "", last: Character = " "
        for c in name { if last.isLowercase, c.isUppercase { out += " " }; out.append(c); last = c }
        return out.split(whereSeparator: { " -".contains($0) }).map(String.init)
    }
    private static func safe(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s).replacingOccurrences(of: "'", with: "['’]") }
    /// Only letters and digits, with accents gone, to look a name up by.
    private static func key(_ s: String) -> String { Phrase.bare(s.folding(options: .diacriticInsensitive, locale: nil)) }

    private static func table(_ lines: [String]) -> (names: [String: String], pattern: String) {
        var names: [String: String] = [:], all: [String] = []
        for line in lines {
            let half = line.components(separatedBy: " = "), isJoined = half[0].hasPrefix("!"), name = isJoined ? String(half[0].dropFirst()) : half[0]
            names[key(name)] = name
            all.append(isJoined ? safe(name) : pieces(name).map(safe).joined(separator: "[ -]?"))
            for other in half.count > 1 ? half[1].components(separatedBy: ", ") : [] { names[key(other)] = name; all.append(safe(other)) }
        }
        // The longest first, so "YouTube Music" isn't just YouTube.
        return (names, edge + "(?:" + all.sorted { $0.count > $1.count }.joined(separator: "|") + ")" + stop)
    }
    private static let known = table(list.components(separatedBy: "\n").filter { !$0.isEmpty })

    /// Apps on this computer whose names aren't words, like GarageBand or OBS.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var installed: (names: [String: String], pattern: String)?
    @MainActor private static var seen: [String] = []
    @MainActor static func add(apps: [String]) {
        guard apps != seen else { return }
        seen = apps
        // Three letters or less, or something out of the dictionary, could be anything.
        let good = apps.filter { a in
            let parts = pieces(a)
            return a.count > 3 && a.count < 30 && known.names[key(a)] == nil && a.allSatisfy { $0.isLetter || $0 == " " } && a.contains(where: \.isUppercase) && (parts.count == 1 ? Rules.isProper(a) : !a.contains(" ") && parts.allSatisfy { $0.count > 2 } || parts.contains { $0.count > 3 && Rules.isProper($0) })
        }
        let new = good.isEmpty ? nil : table(good.map { a in pieces(a).count > 1 && !a.contains(" ") && !Rules.isProper(a) ? "!" + a : a })
        lock.withLock { installed = new }
    }

    static func fix(_ text: String) -> String {
        var s = text
        for t in [known, lock.withLock { installed }].compactMap({ $0 }) { s = Phrase.replace(t.pattern, in: s) { t.names[key($0[0])] } }
        for m in mixed {
            let word = "(" + (sounds[m.name] ?? m.name.lowercased()) + ")", no = m.not.isEmpty ? "" : #"(?!\s+(?:"# + m.not + #")\b)"#
            // "Open Discord", but not "open target dates".
            s = Phrase.replace(#"(\b(?:"# + opens + #")\s+)"# + word + stop + no + ends, in: s) { $0[1] + m.name }
            if !m.before.isEmpty { s = Phrase.replace(#"(\b(?:"# + m.before + #")\s+)"# + word + stop + no + (["Claude", "Apple", "Target", "Chrome", "Notion", "Discord", "Steam", "Kindle", "LinkedIn", "Subway"].contains(m.name) ? ends : ""), in: s) { $0[1] + m.name } }
            if !m.after.isEmpty { s = Phrase.replace(edge + word + #"(\s+(?:"# + m.after + #"))\b"#, in: s) { m.name + $0[2] } }
        }
        return s
    }

    // MARK: Asking the model

    private static let mark = "[A name, or an everyday word?]\n"
    private static func question(_ heard: String, _ m: String, _ kind: String, _ sentence: String) -> String { mark + "“\(heard)” as in \(m), \(kind)?\n" + sentence }
    private static let shots: [(String, String)] = [
        ("target", "Target", "the store", "I left my card at target.", "name"), ("target", "Target", "the store", "They picked the wrong target.", "word"), ("cloud", "Claude", "the AI", "I told cloud to make it shorter.", "name"), ("cloud", "Claude", "the AI", "The cloud is blocking the sun.", "word"),
        ("discord", "Discord", "the chat app", "She sent me a picture through discord.", "name"), ("discord", "Discord", "the chat app", "Money brings discord to a family.", "word"), ("apple", "Apple", "the company", "Apple is raising prices again.", "name"), ("apple", "Apple", "the company", "This apple is mushy.", "word"),
        ("cloud", "Claude", "the AI", "Keep a copy in the cloud.", "word"), ("steam", "Steam", "the game store", "My steam has two hundred games.", "name"), ("shell", "Shell", "the gas station", "The egg shell cracked.", "word"), ("subway", "Subway", "the sandwich place", "Is subway still open?", "name"), ("subway", "Subway", "the sandwich place", "The subway smells weird.", "word"), ("ring", "Ring", "the doorbell camera company", "She lost her ring.", "word"),
        ("slack", "Slack", "the work chat app", "Give me a little slack here.", "word"), ("slack", "Slack", "the work chat app", "Look at slack when you get a chance.", "name"), ("unity", "Unity", "the program for making games", "The song is about love and unity.", "word"), ("zoom", "Zoom", "the video call app", "This lens has an amazing zoom.", "word"),
        ("delta", "Delta", "the airline", "We always fly delta.", "name"), ("excel", "Excel", "the spreadsheet app", "She excels at chess, and I excel at naps.", "word"),
    ].map { (question($0.0, $0.1, $0.2, $0.3), $0.4) }

    /// Names the rules weren't sure about, with where they are.
    static func unsure(_ text: String) -> [(range: Range<String.Index>, name: String, kind: String)] {
        var out: [(range: Range<String.Index>, name: String, kind: String)] = []
        for m in mixed where !m.kind.isEmpty {
            // "An apple" is never the company, and "the subway" is the train. But "the target near my house" is the store.
            let some = m.name == "Zoom" ? #"(?<!\b(?:good|great|better|best|bad|optical|digital)\s)"# : #"(?<!\b(?:an?|each|every|another|two|three|one|no|any|this|that|which|what|some|more|much|enough|good|great|better|best|bad)\s)"#
            let mine = ["Target", "Discord", "Claude", "Zoom"].contains(m.name) ? "" : #"(?<!\b(?:the|my|your|his|her|our|their|its|these|those)\s)"#
            // "They had to chase him" is something people do.
            let does = #"(?!(?<=\b(?:to|will|can|could|would|should|gonna|let['’]s|don['’]t|didn['’]t|i|we|they|you) \w{1,12})\s+(?:me|him|her|it|them|us|you|the|an?|my|your|his|their|our|in|out|past|up|down|off|away|back)\b)"#
            guard let regex = try? NSRegularExpression(pattern: edge + some + mine + "(?:" + (sounds[m.name] ?? m.name.lowercased()) + ")" + stop + (["Chase", "Steam", "Excel", "Zoom", "Snap", "Echo", "Discover", "Signal", "Square", "Shell", "Procreate"].contains(m.name) ? does : ""), options: .caseInsensitive) else { continue }
            for hit in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) { if let r = Range(hit.range, in: text), text[r] != m.name { out.append((r, m.name, m.kind)) } }
        }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    nonisolated(unsafe) private static var answers: [String: Bool] = [:]
    /// The same question gets asked again while someone goes on talking, so the answers are kept.
    private static func isName(_ ask: String, _ r: CleanRules) async -> Bool {
        let key = Phrase.words(ask).map { Phrase.bare($0) }.joined(separator: " ")
        if let known = lock.withLock({ answers[key] }) { return known }
        guard let answer = try? await Thinker.shared.ask(Cleaner.prompt(r, more: shots) + [["role": "user", "content": ask]], longest: 4) else { return false }
        let isIt = Phrase.bare(answer) == "name"
        lock.withLock { if answers.count > 300 { answers = [:] }; answers[key] = isIt }
        return isIt
    }

    /// "I went to target yesterday" is about the store, and "we hit our target" isn't. The model reads the sentence and says which.
    static func settle(_ text: String, _ r: CleanRules) async -> String {
        let all = unsure(text)
        // A long text full of them isn't worth the wait.
        guard !all.isEmpty, all.count <= 6 else { return text }
        var out = text
        for one in all.reversed() {
            let start = text[..<one.range.lowerBound].range(of: #"[.!?\n]\s+(?=[^.!?\n]*$)"#, options: .regularExpression)?.upperBound ?? text.startIndex
            let end = text[one.range.upperBound...].firstIndex { ".!?\n".contains($0) }.map { text[$0] == "\n" ? $0 : text.index(after: $0) } ?? text.endIndex
            var from = start, to = end
            // "I went to target, and we hit our target" has two different ones, so each gets only its own part.
            if Phrase.words(String(text[start..<end])).count(where: { Phrase.bare($0) == Phrase.bare(text[one.range]) }) > 1 {
                let parts = #"[,;]\s+|\s+(?=(?:and|but|so|because|then)\s)"#
                if let cut = text.range(of: "(?:" + parts + ")(?!.*(?:" + parts + "))", options: .regularExpression, range: start..<one.range.lowerBound) { from = cut.upperBound }
                if let cut = text.range(of: parts, options: .regularExpression, range: one.range.upperBound..<end) { to = cut.lowerBound }
            }
            if await isName(question(String(text[one.range]).lowercased(), one.name, one.kind, String(text[from..<to])), r) { out.replaceSubrange(one.range, with: one.name) }
        }
        return out
    }
}
