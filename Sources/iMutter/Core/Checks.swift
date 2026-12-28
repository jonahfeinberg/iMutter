import AppKit
import SwiftUI
import AVFoundation
import Foundation

/// Tests run from the command line: `iMutter --check text cases.tsv` and `iMutter --check audio file.wav …`.
enum Checks {
    static func run(_ arguments: [String]) async {
        let rest = Array(arguments.drop { $0 != "--check" }.dropFirst())
        do {
            switch rest.first {
            case "text": try await text(rest[1])
            case "screen": for file in rest.dropFirst() { try await screen(file) }
            case "look": await look()
            case "file": try await file(rest[1], rest.count > 2 ? rest[2] : nil)
            case "link": try await link(rest[1])
            case "edge": await edge(rest[1])
            case "edit": try await edit(rest[1])
            case "spoken": await spoken()
            case "orders": try await orders(rest[1])
            case "hold": try await hold(Array(rest.dropFirst()))
            case "shape": try await shape(rest[1])
            case "audio": for file in rest.dropFirst() { try await audio(file) }
            case "flow": for file in rest.dropFirst() { try await flow(file) }
            case "letgo": for file in rest.dropFirst() { try await letgo(file) }
            case "extras": try await extras(Array(rest.dropFirst()))
            case "windows": await windows(rest[1], only: rest.count > 2 ? rest[2] : "")
            case "type": await type()
            case "update": await update(rest[1])
            case "setup": await setup(rest[1])
            case "download": await download(rest[1], upTo: rest.count > 2 ? Double(rest[2]) ?? 0.15 : 0.15)
            case "keys": await keys()
            case "hover": await hover(rest[1])
            case "menus": for app in NSWorkspace.shared.runningApplications where rest.contains(app.bundleIdentifier ?? "") {
                guard let bar = AX.element(AX.app(app.processIdentifier), kAXMenuBarAttribute) else { print("no menus"); continue }
                for top in AX.children(bar) { for m in AX.children(top) { print(AX.text(top, kAXTitleAttribute) ?? "", AX.children(m).map { AX.text($0, kAXTitleAttribute) ?? "" }) } }
            }
            case "play": await play()
            case "news": await news()
            case "tabs": await tabs()
            case "preview": await preview()
            case "noon": await noon()
            case "quotes": try await quotes(rest[1])
            case "card": await card()
            case "sizes": await sizes(rest[1])
            // Presses Return in another copy, like someone going through the tour.
            case "returns": for _ in 0..<(LoginItem.isOn ? 4 : 5) { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.postToPid(Int32(rest[1]) ?? 0) }; try? await Task.sleep(for: .seconds(1.2)) }
            case "menu": await menu()
            case "linked": await linked(rest[1], rest[2])
            case "sides": await sides(rest[1])
            case "act": await act(Array(rest.dropFirst()))
            case "learn": await learn()
            case "memory": try await memory()
            case "move": await move(rest[1])
            case "uninstall": await uninstall(everything: rest.count > 1 && rest[1] == "all")
            case "scenes": await scenes(rest[1])
            default: print("Say what to check: text, audio, flow, windows or type.")
            }
        } catch { print("Failed:", error.localizedDescription) }
        await LanguageModel.shared.unload()
    }

    private static func text(_ path: String) async throws {
        var start = Date()
        try await LanguageModel.shared.load()
        let rules = CleanRules()
        _ = try await Cleaner.clean("Hello there.", rules)
        print(String(format: "ready in %.1f s", Date().timeIntervalSince(start)))
        var right = 0, total = 0, times: [Double] = []
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.components(separatedBy: "\t").map { $0.replacingOccurrences(of: "\\n", with: "\n") }
            guard parts.count == 2 else { continue }
            start = Date()
            let said = Rules.heard(parts[0], Choices(), Place()), used = Cleaner.needsModel(said, rules)
            let got = used ? try await Cleaner.clean(said, rules) : said
            if used { times.append(Date().timeIntervalSince(start)) }
            let same = parts[1].components(separatedBy: "|").contains { squash($0) == squash(got) && (!$0.contains("\"") || Quotes.survive(got, from: $0)) && $0.split(separator: "\n").count == got.split(separator: "\n").count }
            total += 1
            right += same ? 1 : 0
            if !same { print("DIFF\n  said \(parts[0])\n  want \(parts[1])\n  got  \(got)") }
        }
        times.sort()
        print("\(right)/\(total) right;", times.isEmpty ? "" : String(format: "model used %d times, typical %.2f s, slowest %.2f s", times.count, times[times.count / 2], times.last!))
    }

    /// Quotes, exactly as they'd be typed, commas and periods too. A third column is how it looks when texting.
    private static func quotes(_ path: String) async throws {
        try await LanguageModel.shared.load()
        let rules = CleanRules(), c = Choices(), text = Place(bundle: "com.apple.MobileSMS")
        var right = 0, all = 0
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 2 else { continue }
            let said = Rules.heard(parts[0], c, Place()), clean = Cleaner.needsModel(said, rules) ? try await Cleaner.clean(said, rules) : said
            var pairs = [(Rules.finish(clean, choices: c, place: Place()).text, parts[1])]
            if parts.count > 2 { pairs.append((Rules.finish(clean, choices: c, place: text).text, parts[2])) }
            for (got, want) in pairs { all += 1; if want.components(separatedBy: "|").contains(got) { right += 1 } else { print("DIFF\n  said \(parts[0])\n  want \(want)\n  got  \(got)") } }
        }
        print("quotes \(right)/\(all) right")
    }

    /// Everything between the microphone and the keyboard: what would be typed, moment by moment.
    @MainActor
    private static func flow(_ path: String) async throws {
        let all = try samples(path), choices = Choices(), rules = CleanRules()
        try await SpeechEngine.shared.load()
        try await LanguageModel.shared.load()
        _ = try await Cleaner.clean("Hello there.", rules)
        let listener = LiveListener(), composer = Composer(rules: rules), start = Date()
        var at = 0, steady = Steady(), last = "", rewrites = 0
        composer.makesParagraphs = true
        var printed = "", tried = ""
        await Cleaner.warmUp(rules)
        func show() {
            let text = Rules.finish(composer.text, choices: choices, place: Place(), isFinal: false).text
            guard text != last else { return }
            if !text.hasPrefix(last) { rewrites += 1 }
            last = text
            print(String(format: "%5.2f", Date().timeIntervalSince(start)), text.replacingOccurrences(of: "\n", with: " / "))
        }
        composer.onChange = { show() }
        print("== \(URL(filePath: path).lastPathComponent) \(String(format: "%.1f s", Double(all.count) / 16000))")
        while at < all.count {
            let now = min(all.count, Int(Date().timeIntervalSince(start) * 16000))
            await listener.add(Array(all[at..<now]))
            at = now
            if let heard = try await listener.read() {
                composer.hear(Rules.heard(steady.take(heard), choices, Place()), quiet: heard.quiet)
                show()
                if heard.quiet >= 0.8, heard.text != tried { tried = heard.text; if let text = await composer.printable({ Spoken.beforeEnter($0, sendIt: true, pressEnter: true) ?? $0 }), text != printed { printed = text; composer.didPrint(text); print(String(format: "TYPES at %.2f, %.2f s into the pause:", Date().timeIntervalSince(start), heard.quiet), text) } }
            }
            try await Task.sleep(for: .milliseconds(90))
        }
        // Nobody lets go in the same instant they stop talking.
        let letGo = Date().addingTimeInterval(0.35)
        while Date() < letGo {
            await listener.add([Float](repeating: 0, count: 1440))
            if let heard = try await listener.read() { composer.hear(Rules.heard(steady.take(heard), choices, Place()), quiet: heard.quiet); show() }
            try await Task.sleep(for: .milliseconds(90))
        }
        let began = Date()
        composer.prepare()
        // The app also waits this long for the last sound to arrive.
        try await Task.sleep(for: .milliseconds(120))
        let heard = try await listener.finish()
        let text = Rules.finish(await composer.finish({ Spoken.beforeEnter($0, sendIt: true, pressEnter: true) ?? $0 }(Rules.heard(heard.text, choices, Place()))), choices: choices, place: Place()).text
        print("FINAL", text, String(format: "(%.2f s after letting go, %d live rewrites)", Date().timeIntervalSince(began), rewrites))
    }

    /// How quickly a file is read, and how many words are wrong if there's a text to compare with.
    private static func file(_ path: String, _ text: String?) async throws {
        try await SpeechEngine.shared.load()
        let start = Date(), out = Box()
        try await SoundFile.transcribe(URL(filePath: path)) { t, _ in out.text = t }
        let spent = Date().timeIntervalSince(start), length = (try? await AVURLAsset(url: URL(filePath: path)).load(.duration).seconds) ?? 0
        let got = await out.text
        print(String(format: "%.1f s of sound in %.2f s", length, spent), "\n" + got)
        guard let text else { return }
        let want = Phrase.words(try String(contentsOfFile: text, encoding: .utf8)).map(Phrase.bare), have = Phrase.words(got).map(Phrase.bare), all = Array(repeating: want, count: max(1, Int((Double(have.count) / Double(want.count)).rounded()))).flatMap { $0 }
        print("words wrong:", Dictionary(grouping: all, by: { $0 }).reduce(0) { n, w in n + abs(w.value.count - have.filter { $0 == w.key }.count) }, "of", all.count)
    }
    @MainActor private final class Box { var text = ""; nonisolated init() {} }

    @MainActor private static func link(_ s: String) async throws {
        guard let url = Links.read(s) else { return print("not a link") }
        var start = Date()
        do {
            let got = try await Links.shared.get(url) { _, _ in }
            print(String(format: "“%@” in %.1f s", got.title, Date().timeIntervalSince(start)))
            start = Date()
            var text = ""
            try await SoundFile.transcribe(got.file) { t, _ in text = t }
            try? FileManager.default.removeItem(at: got.folder)
            print(String(format: "%d words in %.2f s:", Phrase.words(text).count, Date().timeIntervalSince(start)), text.prefix(600))
        } catch is Links.NeedsHelper { print("needs yt-dlp") }
    }

    /// Files, plugins, voice matching, snippets and styles. Give it a recording of one voice, then of another.
    @MainActor
    private static func extras(_ files: [String]) async throws {
        var text = ""
        try await SoundFile.transcribe(URL(filePath: files[0])) { t, _ in text = t }
        print("file:", text)
        let me = try samples(files[0]), other = try samples(files[1]), had = await Voice.shared.isTaught
        if had { print("voice: skipped, one is already saved") } else {
            let learned = await Voice.shared.learn(me)
            print("voice: learned \(learned), me \(await Voice.shared.isMe(Array(me.prefix(48000)))), other \(await Voice.shared.isMe(Array(other.prefix(48000))))")
            await Voice.shared.forget()
        }
        print("plugins:", Plugin.all().map(\.id), await Plugin.apply("hello there", on: Plugin.all().map(\.id)))
        var c = Choices(), place = Place(bundle: "com.apple.MobileSMS", before: "ok so")
        c.words.append(KnownWord(word: "Aziz", heardAs: ["a Cs"]))
        for s in ["Yes, I'm coming with Maya.", "Shrug.", "Tell a Cs I'm running late"] { print("friends:", Rules.finish(s, choices: c, place: place).text) }
        for e in [WritingStyle.relaxed, "Hey Maya, Im running late so dont wait for me. can u meet at 7:30 p.m. instead? i think Sams coming 2", "HEY MAYA"] {
            let w = WritingStyle(name: "x", example: e)
            print("style:", w.apply("I’m here! Will you call Priya at 8 PM? Maya said it’s fine, you know.", keeping: [], isFinal: true), w.swaps)
        }
        place = Place(bundle: "com.apple.Notes", before: "First line.\n")
        let r = Rules.finish("This is **big**. New line paste my clipboard here.", choices: c, place: place, clipboard: "COPIED")
        print("notes:", r)
        print("fixes:", Dictation.fixes(from: "I saw Zeez at lunch", to: "I saw Aziz at lunch"))
    }

    /// How much memory the model takes, before, during and after.
    private static func memory() async throws {
        func show(_ when: String) async { print(when, String(format: "%.2f GB", Double(await LanguageModel.shared.memory()) / 1e9)) }
        await show("before:")
        try await LanguageModel.shared.load()
        await show("loaded:")
        for i in 0..<8 { _ = try await LanguageModel.shared.ask([["role": "user", "content": "Fix the mistakes: um number \(i) lets meet tuesday wait i meant thursday"]], longest: 400) }
        await show("after 8 questions:")
        await LanguageModel.shared.unload()
        await show("unloaded:")
    }

    /// Short forms, learning from corrections, and which keys can be used.
    @MainActor
    private static func learn() {
        var right = 0, all = 0
        func same<T: Equatable>(_ name: String, _ got: T, _ want: T) { all += 1; if got == want { right += 1 } else { print("DIFF \(name)\n  want \(want)\n  got  \(got)") } }
        var text = WritingStyle(name: "Texting", example: WritingStyle.phrase)
        text.short = Dictionary(uniqueKeysWithValues: WritingStyle.shorthand)
        for (said, want) in [("I don’t know, because it’s late.", "idk, bc it’s late."), ("I dont know.", "idk."), ("What the fuck is that?", "wtf is that?"), ("What the f*** is that?", "wtf is that?"), ("I’m going to the store.", "I’m going to the store."), ("I’m going to call.", "I’m gonna call."), ("You’re right.", "You’re right."), ("Is that your dog?", "Is that ur dog?"), ("What kind of music?", "What kind of music?"), ("I’m kind of tired.", "I’m kinda tired."), ("Shut the fuck up.", "stfu."), ("That’s cool as f***.", "That’s cool af."), ("For fuck’s sake.", "ffs."), ("Laughing my ass off.", "lmao."), ("Oh my gosh, thank you so much!", "omg, tysm!"), ("I don’t fucking care.", "idfc."), ("See you later.", "cya."), ("What’s up?", "sup?"), ("Not gonna lie, I love you.", "ngl, ily."), ("To be honest, whatever.", "tbh, wtv."), ("What do you mean?", "wdym?"), ("I love you all the time.", "ily all the time."), ("If you know, you know.", "iykyk."), ("Let me know.", "lmk."), ("I guess so.", "ig so."), ("You and your dog are great.", "u and ur dog r gr8."), ("I love the beach.", "I luv the beach."), ("We’re in love.", "We’re in love."), ("Your yourself is showing.", "ur yourself is showing."), ("Young people.", "Young ppl."), ("I’m going to the store.", "I’m going to the store."), ("I’m going to call you.", "I’m gonna call u."), ("Because of you.", "bc of u."), ("It’s a sort of cake.", "It’s a sort of cake."), ("Tomorrow’s game.", "Tomorrow’s game."), ("By the way, are you okay?", "btw, r u ok?"), ("With you, without you.", "w/ u, w/o u."), ("Good night!", "gn!"), ("Please, let me know.", "pls, lmk.")] {
            same("short: " + said, text.apply(said, keeping: [], isFinal: true).lowercased(), want.lowercased())
        }
        func fix(_ old: String, _ new: String, short: [String: String]? = nil, example: String = WritingStyle.phrase) -> (WritingStyle, [String]) { var s = WritingStyle(name: "Texting", example: example); s.short = short; let said = s.learn(from: old, to: new); return (s, said) }
        same("learns bc", fix("I left because it rained.", "I left bc it rained.").0.short ?? [:], ["because": "bc"])
        same("learns cuz", fix("I left because it rained.", "I left cuz it rained.").0.short ?? [:], ["because": "cuz"])
        same("learns idk", fix("I don’t know if he is.", "idk if he is.").0.short ?? [:], ["I don’t know": "idk"])
        same("unlearns bc", fix("I left bc it rained.", "I left because it rained.", short: ["because": "bc"]).0.short ?? [:], [:])
        same("Friday isn’t short for tomorrow", fix("See you tomorrow.", "See you Friday.").1, [])
        same("a real edit", fix("Bring the red folder.", "Bring the blue folder.").1, [])
        same("adding a sentence", fix("See you soon.", "See you soon. Love you.").1, [])
        same("no last period", fix("See you soon.", "See you soon").0.lastPeriod, false)
        same("last period", fix("see you soon", "see you soon.", example: WritingStyle.lowercase).0.lastPeriod, true)
        same("lowercase", fix("See you soon.", "see you soon.").0.capitals, false)
        same("capitals", fix("see you soon", "See you soon", example: WritingStyle.lowercase).0.capitals, true)
        same("no apostrophes", fix("Don’t go.", "Dont go.").0.apostrophes, false)
        same("apostrophes", fix("dont go", "don’t go", example: WritingStyle.lowercase).0.apostrophes, true)
        same("no commas", fix("Well, see you.", "Well see you.").0.commas, false)
        same("commas", fix("Well see you", "Well, see you", example: WritingStyle.relaxed).0.commas, true)
        same("small i", fix("Today I went.", "Today i went.").0.capitalI, false)
        same("capital I", fix("today i went", "today I went", example: WritingStyle.lowercase).0.capitalI, true)
        same("a change of plan isn’t a spelling", Dictation.fixes(from: "See you Tuesday", to: "See you Thursday").count, 0)
        same("a name is", Dictation.fixes(from: "I saw Zeez at lunch", to: "I saw Aziz at lunch").map { "\($0) \($1)" }, ["Zeez Aziz"])
        func been(_ said: String, _ place: Place = Place(), knows: Bool = false) -> String { var c = Choices(); if knows { c.words.append(KnownWord(word: "Ben")) }; return Rules.been(said, c, place) }
        same("been", been("How's your day, Ben?"), "How's your day been?")
        same("been, no comma", been("How’s your first week Ben?"), "How’s your first week been?")
        same("how have you been", been("How have you, Ben?"), "How have you been?")
        same("Ben, asked how it's going", been("How's it going, Ben?"), "How's it going, Ben?")
        same("Ben's mom", been("How's your mom, Ben?"), "How's your mom, Ben?")
        same("Ben's day", been("How's Ben's day?"), "How's Ben's day?")
        same("How is", been("How is your day, Ben?"), "How is your day, Ben?")
        same("writing to Ben", been("How's your day, Ben?", Place(before: "Hi Ben! ")), "How's your day, Ben?")
        same("knows a Ben", been("How's your day, Ben?", knows: true), "How's your day, Ben?")
        func put(_ said: String, _ before: String, _ after: String) -> String { before + Rules.finish(said, choices: Choices(), place: Place(before: before, after: after)).text + after }
        same("middle, before the space", put("Really.", "I can't", " explain it. I"), "I can't really explain it. I")
        same("middle, after the space", put("Really.", "I can't ", "explain it."), "I can't really explain it.")
        same("middle, a question", put("Really?", "I can't", " explain it."), "I can't really explain it.")
        same("middle, a name", put("Maya.", "Tell ", "about it."), "Tell Maya about it.")
        same("middle, before a comma", put("Tomorrow.", "See you", ", maybe."), "See you tomorrow, maybe.")
        same("between sentences", put("It was fun.", "I went.", " Then I left."), "I went. It was fun. Then I left.")
        same("at the end", put("Really.", "I can't", ""), "I can't really.")
        same("before a new line", put("It was fun.", "I went.", "\nThen I left."), "I went. It was fun.\nThen I left.")
        same("carrying on", put(" Really.", "I can't", " explain it."), "I can't really explain it.")
        same("I meant reaches back", Composer.changesEarlier("I meant really."), true)
        same("talk keys", Shortcut.talk.labels, ["Fn", "Space"])
        same("letter keys", Shortcut(key: 2, control: true, option: true).labels, ["Control", "Option", "D"])
        same("plain letters refused", Shortcut(key: 2).problem != nil, true)
        same("shift letters refused", Shortcut(key: 2, shift: true).problem != nil, true)
        same("Command-C refused", Shortcut(key: 8, command: true).problem != nil, true)
        same("F5 allowed", Shortcut(key: 96).problem == nil, true)
        same("sounds missing", Choices.Sounds.allCases.filter { s in s != .off && [Chime.Kind.start, .stop, .error].contains { Chime.url($0, s) == nil } }.map(\.rawValue), [])
        let mine = Choices()
        same("choices survive saving", (try? JSONDecoder().decode(Choices.self, from: JSONEncoder().encode(mine))) == mine, true)
        same("every sound can be drawn", Choices.Sounds.allCases.filter { $0 != .off && (Chime.shape($0).max() ?? 0) < 0.99 }.map(\.rawValue), [])
        print("\(right)/\(all) right")
    }

    /// Pictures of the animated examples, through two rounds.
    @MainActor
    private static func scenes(_ folder: String) async {
        let show = VStack(spacing: 0) {
            QuoteShow(examples: Scenes.hello, type: 54).frame(height: 330)
            HStack(spacing: 0) { QuoteShow(examples: Scenes.privacy, type: 48).frame(width: 450); SpokenShow(examples: Scenes.live, quoteSize: 21) { $0.frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading).padding().background(.white) }.padding(20) }.frame(height: 300)
        }.frame(width: 900).background(Color(red: 0.75, green: 0.89, blue: 1))
        let window = NSWindow(contentRect: .init(x: 100, y: 100, width: 900, height: 630), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentView = NSHostingView(rootView: show)
        window.orderFrontRegardless()
        for i in 0..<48 {
            let p = Process()
            p.executableURL = URL(filePath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", folder + "/scene-" + String(format: "%02d", i) + ".png"]
            try? p.run()
            try? await Task.sleep(for: .milliseconds(200))
        }
        try? await Task.sleep(for: .seconds(1))
        window.close()
    }

    /// Saves a picture of every settings page and setup step.
    @MainActor
    private static func windows(_ folder: String, only: String) async {
        if ProcessInfo.processInfo.environment["FN"] != nil { Settings.shared.choices.talkKey = .fnAlone }
        func shoot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(Int(ProcessInfo.processInfo.environment["WAIT"] ?? "") ?? 450))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) else { print("no window for", name); return }
            let process = Process()
            process.executableURL = URL(filePath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", folder + "/" + name + ".png"]
            try? process.run()
            process.waitUntilExit()
        }
        if only == "quiet" {
            // Behind everything, for while someone's using the Mac.
            Windows.shared.isHidden = true
            print("history:", Settings.shared.choices.history.rawValue, "opens at login:", LoginItem.isOn)
            if SetupWindow.shared.showNews() { await shoot("news"); SetupWindow.shared.close() }
            print("note:", Settings.shared.historyNote ?? "none")
            SetupWindow.shared.show(step: .login)
            await shoot("login")
            SetupWindow.shared.close()
            for page in [SettingsWindow.Page.privacy, .bubble, .about] { SettingsWindow.shared.show(page); await shoot(page.rawValue) }
            return
        }
        Overlay.shared.begin()
        if Paths.pretend("IMUTTER_HOME") != nil { Downloads.shared.getLanguage() }
        for (name, alert) in [("ask-move", Mover.question(replaces: false)), ("ask-replace", Mover.question(replaces: true)), ("ask-uninstall", Uninstall.question())] {
            alert.layout()
            alert.window.orderFrontRegardless()
            await shoot(name)
            alert.window.orderOut(nil)
        }
        if only == "asks" { return }
        if only == "find" {
            // The page about Settings, through one round, and after the real icon is clicked.
            SetupWindow.shared.show(step: .find)
            for i in 0..<9 { await shoot("find-\(i)") }
            MenuBar.shared.menuWillOpen(NSMenu())
            try? await Task.sleep(for: .seconds(1))
            return await shoot("find-found")
        }
        if Paths.pretend("IMUTTER_HOME") != nil, ProcessInfo.processInfo.environment["MINE"] != nil { Settings.shared.choices.commands = [.init(say: "Homework time", steps: [.init(kind: .site, what: "docs.google.com"), .init(kind: .order, what: "pause the music")]), .init(say: "Movie night", steps: [.init(kind: .app, what: "/System/Applications/TV.app"), .init(kind: .order, what: "make me a sandwich")])] }
        if only != "setup" { FileWindow.shared.open(); await shoot("file"); NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }?.close() }
        for page in SettingsWindow.Page.allCases where only != "setup" && (only != "click" || page == .general) && only != "news" { SettingsWindow.shared.show(page); let name = "settings-" + page.rawValue.replacingOccurrences(of: " ", with: "-")
            await shoot(name)
            // The bottom of the page too.
            func scroller(_ v: NSView?) -> NSScrollView? { (v as? NSScrollView) ?? v?.subviews.lazy.compactMap { scroller($0) }.first }
            if let s = scroller(NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }?.contentView), let page = s.documentView, page.frame.height > s.contentView.bounds.height + 8 {
                s.contentView.scroll(to: .init(x: 0, y: page.isFlipped ? page.frame.height - s.contentView.bounds.height : 0))
                await shoot(name + "-end")
            }
        }
        print("in the Dock while open:", NSApp.activationPolicy() == .regular)
        SettingsWindow.shared.close()
        try? await Task.sleep(for: .milliseconds(600))
        print("in the Dock after closing:", NSApp.activationPolicy() == .regular)
        for step in SetupWindow.Step.allCases where only != "settings" && (only != "click" || step == .click) && (only != "news" || [.news, .login, .bubble].contains(step)) { SetupWindow.shared.show(step: step); try? await Task.sleep(for: .seconds(1.4)); await shoot("setup-" + String(format: "%02d", step.rawValue)); SetupWindow.shared.close(); try? await Task.sleep(for: .milliseconds(60)) }
    }

    /// Types into the test window (tests/TypeBox.swift), which must be in front.
    @MainActor
    private static func type() async {
        guard AX.isAllowed else { return print("Needs Accessibility.") }
        guard NSWorkspace.shared.frontmostApplication?.localizedName == "TypeBox", let field = TypingField() else { return print("TypeBox isn’t in front.") }
        var right = 0
        let steps = ["Let’s meet", "Let’s meet on Tuesday at noon, if that works for everyone", "Let’s meet on Thursday at noon, if that works for everyone", "Let’s meet on Thursday at noon. 🫠 x² ¯\\_(ツ)_/¯", "Things:\n- Eggs\n- Oat milk\n", "", "Done."]
        for (i, step) in steps.enumerated() {
            let start = Date(), ok = await field.write(step), spent = Date().timeIntervalSince(start)
            try? await Task.sleep(for: .milliseconds(150))
            let got = AX.element(AX.app(field.pid), kAXFocusedUIElementAttribute).flatMap { AX.text($0, kAXValueAttribute) } ?? "?"
            let want = (field.place.before ?? "") + step
            if ok, got == want { right += 1 } else { print("DIFF step \(i) ok=\(ok)\n  want \(want.debugDescription)\n  got  \(got.debugDescription)") }
            print(String(format: "step %d took %.0f ms", i, spent * 1000), field.bounds(of: .init(location: 0, length: 4)).map { "at \($0)" } ?? "no position")
        }
        print("\(right)/\(steps.count) typed right")
        // Correcting something should change the saved style. Put back afterwards.
        let saved = Settings.shared.choices
        Dictation.shared.learn(from: "I left because it rained.", to: "I left bc it rained.", in: Place(bundle: "com.apple.MobileSMS"))
        print("learned from a correction:", Settings.shared.choices.styles.contains { $0.short?["because"] == "bc" })
        Settings.shared.choices = saved
    }

    static func squash(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace && !",.!?;:\"“”".contains($0) } }

    static func samples(_ path: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: URL(filePath: path))
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: input)
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * 16000 / file.processingFormat.sampleRate) + 64)!
        var used = false
        AVAudioConverter(from: file.processingFormat, to: format)!.convert(to: output, error: nil) { _, status in
            status.pointee = used ? .endOfStream : .haveData
            used = true
            return input
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    /// Plays a recording into the listener at real speed.
    private static func audio(_ path: String) async throws {
        let all = try samples(path)
        try await SpeechEngine.shared.load()
        let chime = ProcessInfo.processInfo.environment["CHIME"].flatMap { try? samples($0) }, listener = LiveListener(chime: chime)
        var at = 0, reads: [Double] = [], last = ""
        let start = Date()
        print("== \(URL(filePath: path).lastPathComponent) \(String(format: "%.1f s", Double(all.count) / 16000))")
        while at < all.count {
            let now = min(all.count, Int(Date().timeIntervalSince(start) * 16000))
            await listener.add(Array(all[at..<now]))
            at = now
            let began = Date()
            if let heard = try await listener.read(), heard.text != last {
                last = heard.text
                print(String(format: "%5.2f", Date().timeIntervalSince(start)), last)
            }
            reads.append(Date().timeIntervalSince(began))
            try await Task.sleep(for: .milliseconds(120))
        }
        let began = Date(), final = try await listener.finish()
        reads.sort()
        print("FINAL", final.text)
        print(String(format: "read typical %.0f ms, slowest %.0f ms, last pass %.0f ms", reads[reads.count / 2] * 1000, reads.last! * 1000, Date().timeIntervalSince(began) * 1000))
    }

    /// Lets go of the keys at many different moments, also in the middle of a read. Words that were heard must never vanish.
    private static func letgo(_ path: String) async throws {
        let all = try samples(path) + [Float](repeating: 0.0001, count: 24000)
        try await SpeechEngine.shared.load()
        var lost = 0, tried = 0
        for end in stride(from: 16000, through: all.count, by: 2000) {
            for wait in [0, 15, 40] {
                let listener = LiveListener()
                var at = max(0, end - 32000), live = ""
                await listener.add(Array(all[..<at]))
                while at < end { let next = min(end, at + 4000); await listener.add(Array(all[at..<next])); at = next; if at < end, let heard = try await listener.read() { live = heard.text } }
                let reading = Task { _ = try? await listener.read() }
                try await Task.sleep(for: .milliseconds(wait))
                reading.cancel()
                await reading.value
                let final = try await listener.finish().text, had = Phrase.words(live).count, got = Phrase.words(final).count
                tried += 1
                if had > 1, got * 2 < had { lost += 1; if lost <= 3 { print(String(format: "LOST at %.2f s:", Double(end) / 16000), live, "->", final.isEmpty ? "(nothing)" : final) } }
            }
        }
        print("\(URL(filePath: path).lastPathComponent): \(tried - lost)/\(tried) kept")
    }

    /// Presses made-up keys and checks what the shortcut code does. Nothing is really typed.
    @MainActor
    private static func keys() async {
        let saved = Settings.shared.choices
        defer { Settings.shared.choices = saved }
        var right = 0, all = 0
        let fn = 63, space = 49, delete = 51, shift = 56, globe = 179, fnFlag = CGEventFlags.maskSecondaryFn
        func run(_ name: String, talk: Shortcut, literal: Shortcut = .literal, _ steps: [(CGEventType, Int, CGEventFlags, Int)], _ want: String) async {
            Settings.shared.choices.talkKey = talk
            Settings.shared.choices.literalKey = literal
            Settings.shared.choices.usesLiteralKey = true
            let k = Hotkey()
            var said: [String] = []
            k.onStart = { said.append($0 ? "literal" : "start") }
            k.onStop = { said.append("stop") }
            k.onTap = { said.append("tap") }
            k.onAbort = { said.append("abort") }
            k.onHandsFree = { said.append("handsfree") }
            k.onDisturb = { said.append("typed") }
            for (type, key, flags, wait) in steps {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp)!
                e.type = type
                e.flags = flags
                if k.handle(type, e) { said.append("(kept)") }
                try? await Task.sleep(for: .milliseconds(wait))
            }
            try? await Task.sleep(for: .milliseconds(200))
            let got = said.joined(separator: " ")
            all += 1
            if got == want { right += 1 } else { print("DIFF \(name)\n  want \(want)\n  got  \(got)") }
        }
        let down = CGEventType.keyDown, up = CGEventType.keyUp, mod = CGEventType.flagsChanged, both: CGEventFlags = [fnFlag, .maskShift]
        await run("hold Fn", talk: .fnAlone, [(mod, fn, fnFlag, 500), (mod, fn, [], 0)], "start stop")
        await run("quick tap does nothing", talk: .fnAlone, [(mod, fn, fnFlag, 60), (mod, fn, [], 500)], "")
        await run("slower tap", talk: .fnAlone, [(mod, fn, fnFlag, 190), (mod, fn, [], 0)], "start tap")
        await run("tap twice, then stop", talk: .fnAlone, [(mod, fn, fnFlag, 60), (mod, fn, [], 100), (mod, fn, fnFlag, 60), (mod, fn, [], 500), (mod, fn, fnFlag, 60), (mod, fn, [], 0)], "start handsfree stop")
        await run("Fn Delete still deletes", talk: .fnAlone, [(mod, fn, fnFlag, 60), (down, delete, fnFlag, 40), (up, delete, fnFlag, 40), (mod, fn, [], 0)], "typed")
        await run("slow Fn Delete", talk: .fnAlone, [(mod, fn, fnFlag, 300), (down, delete, fnFlag, 40), (up, delete, fnFlag, 40), (mod, fn, [], 0)], "start abort typed")
        await run("bumping a key while talking", talk: .fnAlone, [(mod, fn, fnFlag, 900), (down, delete, fnFlag, 40), (up, delete, fnFlag, 40), (mod, fn, [], 0)], "start typed stop")
        await run("literal after Fn", talk: .fnAlone, [(mod, fn, fnFlag, 40), (mod, shift, both, 40), (down, space, both, 500), (up, space, both, 10), (mod, shift, fnFlag, 10), (mod, fn, [], 0)], "literal (kept) stop (kept)")
        await run("literal after a slow Fn", talk: .fnAlone, [(mod, fn, fnFlag, 300), (mod, shift, both, 40), (down, space, both, 500), (up, space, both, 10), (mod, shift, fnFlag, 10), (mod, fn, [], 0)], "start abort literal (kept) stop (kept)")
        await run("Shift then Fn is not talking", talk: .fnAlone, [(mod, shift, .maskShift, 40), (mod, fn, both, 400), (mod, fn, .maskShift, 10), (mod, shift, [], 0)], "")
        await run("the globe key is kept", talk: .fnAlone, [(mod, fn, fnFlag, 500), (mod, fn, [], 5), (down, globe, [], 5), (up, globe, [], 0)], "start stop (kept) (kept)")
        await run("Fn Space as before", talk: .talk, [(mod, fn, fnFlag, 200), (down, space, fnFlag, 500), (up, space, fnFlag, 10), (mod, fn, [], 0)], "start (kept) stop (kept)")
        await run("Fn Space, Fn first", talk: .talk, [(mod, fn, fnFlag, 50), (down, space, fnFlag, 500), (mod, fn, [], 10), (up, space, [], 0)], "start (kept) stop (kept)")
        await run("Fn Space twice", talk: .talk, [(mod, fn, fnFlag, 30), (down, space, fnFlag, 60), (up, space, fnFlag, 90), (down, space, fnFlag, 60), (up, space, fnFlag, 10), (mod, fn, [], 0)], "start (kept) tap (kept) handsfree (kept) (kept)")
        await run("only Fn, with Fn Space set", talk: .talk, [(mod, fn, fnFlag, 400), (mod, fn, [], 0)], "")
        // Choosing keys.
        let none = CGEventFlags(), alone: [(CGEventType, Int, CGEventFlags)] = [(mod, fn, fnFlag), (mod, fn, none)], withSpace = [(mod, fn, fnFlag), (down, space, fnFlag), (up, space, fnFlag), (mod, fn, none)]
        for (name, steps, want) in [("records Fn", alone, ["Fn"]), ("records Fn Space", withSpace, ["Fn", "Space"])] {
            let k = Hotkey()
            var picked: [Shortcut] = []
            k.recorder = { picked.append($0) }
            for (type, key, flags) in steps { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp)!; e.type = type; e.flags = flags; _ = k.handle(type, e) }
            all += 1
            if picked.map(\.labels) == [want], picked[0].problem == nil { right += 1 } else { print("DIFF \(name): \(picked.map(\.labels))") }
        }
        print("keys \(right)/\(all) right")
    }

    /// Updates this copy of the app from a pretend release. Only try it on a copy.
    @MainActor
    private static func update(_ feed: String) async {
        let u = Updates.shared
        await u.look(at: URL(string: feed)!, host: "127.0.0.1")
        print("look:", u.message)
        guard u.found != nil else { return }
        let done = await u.replace()
        print("replace:", done, u.message)
        if done { u.reopen(quit: false) }
    }

    /// Goes through the start of setup by pressing Return, like a new user would, and updates if it's offered.
    @MainActor
    private static func setup(_ picture: String) async {
        let s = SetupWindow.shared, u = Updates.shared
        func window() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) } }
        func enter() {
            guard let w = window(), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else { return print("no window") }
            if !w.performKeyEquivalent(with: e) { print("Return did nothing") }
        }
        s.show()
        try? await Task.sleep(for: .milliseconds(ProcessInfo.processInfo.environment["FAST"] == nil ? 1500 : 150))
        let start = Date()
        enter()
        while s.step == .hello, Date().timeIntervalSince(start) < 5 { try? await Task.sleep(for: .milliseconds(50)) }
        print("after Get started:", s.step, String(format: "(%.1f s)", Date().timeIntervalSince(start)), "found:", u.found?.version ?? "nothing", "message:", u.message)
        try? await Task.sleep(for: .milliseconds(900))
        func shoot(_ name: String) { let p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l", "\(window()?.windowNumber ?? 0)", picture + name + ".png"]; try? p.run(); p.waitUntilExit() }
        shoot("")
        guard s.step == .update else { return }
        enter()
        try? await Task.sleep(for: .milliseconds(100))
        while u.isBusy { try? await Task.sleep(for: .milliseconds(20)) }
        print("after Update:", u.message)
        if u.failed { try? await Task.sleep(for: .milliseconds(400)); shoot("-failed") } else { try? await Task.sleep(for: .seconds(5)); print("still open") }
    }

    /// Moves this copy, the way opening a download does. Only for test copies.
    @MainActor
    private static func move(_ folder: String) {
        guard Paths.pretend("IMUTTER_TRASH") != nil else { return print("Only for test copies.") }
        print("moved:", Mover.move(Bundle.main.bundleURL, to: URL(filePath: folder).appending(path: "iMutter.app")) ?? "good")
    }

    @MainActor
    private static func uninstall(everything: Bool) async {
        guard Paths.pretend("IMUTTER_TRASH") != nil, Paths.pretend("IMUTTER_HOME") != nil else { return print("Only for test copies.") }
        print("couldn't remove:", await Uninstall.remove(everything: everything).map(\.path))
    }

    /// Cancels and restarts downloads. Only for test copies, which keep their files somewhere else.
    @MainActor
    private static func download(_ which: String, upTo enough: Double) async {
        guard Paths.pretend("IMUTTER_HOME") != nil else { return print("Only for test copies.") }
        let d = Downloads.shared, isSpeech = which == "speech"
        func status() -> Downloads.Status { isSpeech ? d.speech : d.language }
        func part() -> Double { if case .downloading(let f) = status() { f } else { -1 } }
        func start() { isSpeech ? d.getSpeech() : d.getLanguage() }
        func cancel() { isSpeech ? d.cancelSpeech() : d.cancelLanguage() }
        func wait(_ seconds: Double, until done: () -> Bool) async { let from = Date(); while !done(), Date().timeIntervalSince(from) < seconds { try? await Task.sleep(for: .milliseconds(10)) } }
        func show(_ what: String) { print(which, what, status()) }
        cancel(); show("cancel before starting:")
        start(); await wait(60) { part() > enough }; show("running:")
        let reached = part()
        cancel(); show("canceled:")
        try? await Task.sleep(for: .seconds(1.5)); show("a moment later:")
        start(); await wait(60) { part() > 0 }; let again = part()
        print(which, "carried on from \(String(format: "%.4f", again)), had reached \(String(format: "%.4f", reached)):", again >= reached * 0.7 ? "good" : "STARTED OVER")
        if enough < 0.15 {
            // Stop here, the way quitting does.
            func left() -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter { $0.hasPrefix("CFNetworkDownload_") }.count }
            let before = left()
            cancel()
            try? await Task.sleep(for: .seconds(1.5))
            let stopped = left()
            d.forgetRest()
            print(which, "leftover files: \(before) while running, \(stopped) stopped, \(left()) after quitting")
            return
        }
        // Clicking like mad.
        for _ in 0..<6 { cancel(); start(); try? await Task.sleep(for: .milliseconds(30)) }
        await wait(100) { status() == .ready || { if case .failed = status() { true } else { false } }() }
        show("finished:")
        cancel(); show("cancel when done:")
    }

    /// What was heard, what's on screen, and what it should become.
    @MainActor
    private static func screen(_ path: String) async throws {
        let rules = CleanRules()
        await Cleaner.warmUp(rules)
        var right = 0, total = 0, times: [Double] = []
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 3 else { continue }
            let matcher = SoundMatcher(Screen.terms(in: parts[1])), said = matcher.fixed(Rules.heard(parts[0], Choices(), Place())), maybes = matcher.maybes(said), start = Date()
            let got = Cleaner.needsModel(said, rules) || !maybes.isEmpty ? try await Cleaner.clean(said, rules, maybes: maybes) : said
            if got != said || !maybes.isEmpty { times.append(Date().timeIntervalSince(start)) }
            let same = parts[2].components(separatedBy: "|").contains(got)
            total += 1
            right += same ? 1 : 0
            if !same || ProcessInfo.processInfo.environment["ALL"] != nil { print(same ? "ok" : "DIFF", "\n  said \(parts[0])\n  want \(parts[2])\n  got  \(got)\n  maybe \(maybes.map { $0.heard + " → " + $0.word }), terms \(Screen.terms(in: parts[1]))") }
        }
        print("\(right)/\(total) right;", String(format: "model used %d times, slowest %.2f s", times.count, times.max() ?? 0))
    }

    /// The black shape, moment by moment: opening, words landing, a message, and closing. Pictures are taken inside the app, so nothing else is in them.
    @MainActor
    private static func edge(_ folder: String) async {
        for side in Choices.Side.allCases {
            let model = EdgeModel(), points = ProcessInfo.processInfo.environment["SIZE"].flatMap(Double.init) ?? 40, size = Overlay.room(points)
            model.size = points
            model.side = side
            model.top = side == .top ? 32 : 40
            model.level = { 0.5 }
            let window = NSWindow(contentRect: .init(origin: .init(x: 120, y: 200), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: EdgeWindowView(model: model).background(Color(red: 0.72, green: 0.86, blue: 1)))
            // Behind everything, so it isn't in anyone's way. Pictures of it still work.
            window.orderBack(nil)
            func shoot(_ name: String, count: Int = 1) async {
                for i in 0..<count {
                    let p = Process()
                    p.executableURL = URL(filePath: "/usr/sbin/screencapture")
                    p.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", folder + "/\(side.rawValue)-\(name)\(i).png"]
                    try? p.run()
                    try? await Task.sleep(for: .milliseconds(70))
                }
                // The pictures are taken a moment later than asked.
                try? await Task.sleep(for: .milliseconds(900))
            }
            try? await Task.sleep(for: .milliseconds(300))
            model.isOn = true
            await shoot("a", count: side == .right ? 6 : 1)
            (model.showsEnd, model.text) = (true, "Let’s meet")
            await shoot("b")
            model.text = "Let’s meet Thursday at the park, and bring the blue folder with the drawings in it"
            await shoot("c", count: side == .right ? 5 : 1)
            await shoot("d")
            model.text += " so we can look at them together before the show starts at seven thirty and everybody gets there"
            try? await Task.sleep(for: .milliseconds(700))
            await shoot("e")
            (model.showsEnd, model.title, model.text, model.button) = (false, "Changed to", "Could you please send me the file?", "Undo")
            try? await Task.sleep(for: .milliseconds(700))
            await shoot("f")
            (model.title, model.text, model.button, model.isError) = ("", "The microphone didn’t start.", nil, true)
            await shoot("g")
            model.isOn = false
            await shoot("h", count: side == .right ? 5 : 1)
            window.close()
        }
    }

    /// Selected text, what was said about it, and what has to be true of the result.
    private static func edit(_ path: String) async throws {
        try await LanguageModel.shared.load()
        await Editor.warmUp()
        var right = 0, total = 0, slowest = 0.0
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let p = line.components(separatedBy: "\t").map { $0.replacingOccurrences(of: "\\n", with: "\n") }
            guard p.count == 3 else { continue }
            let start = Date(), got = try await Editor.edit(p[0], spoken: p[1])
            slowest = max(slowest, Date().timeIntervalSince(start))
            let low = got.lowercased(), wrong = p[2].components(separatedBy: "; ").filter { rule in
                let parts = rule.split(separator: ":", maxSplits: 1).map(String.init), value = parts.count > 1 ? parts[1] : "", list = value.lowercased().components(separatedBy: ",")
                return switch parts[0] {
                case "is": squash(got) != squash(value)
                case "has": !list.allSatisfy { $0.components(separatedBy: "|").contains(where: low.contains) }
                case "no": list.contains(where: low.contains)
                case "shorter": got.count >= p[0].count
                case "longer": got.count <= p[0].count
                case "list": got.split(separator: "\n").filter { Phrase.matches(#"^\s*(-|•|\d+\.) "#, String($0)) }.count != Int(value)
                case "changed": got == p[0]
                default: true
                }
            }
            total += 1
            right += wrong.isEmpty ? 1 : 0
            if !wrong.isEmpty || ProcessInfo.processInfo.environment["ALL"] != nil { print(wrong.isEmpty ? "ok" : "DIFF \(wrong)", "\n  had  \(p[0])\n  said \(p[1])\n  got  \(got)") }
        }
        print("\(right)/\(total) right;", String(format: "slowest %.2f s", slowest))
    }

    @MainActor private static func spoken() {
        var right = 0, total = 0
        func same(_ said: String, _ want: String?) {
            let got = Spoken.beforeEnter(said, sendIt: false, pressEnter: true)
            total += 1
            if got == want { right += 1 } else { print("DIFF enter:", said, "→", got ?? "nil", "wanted", want ?? "nil") }
        }
        same("See you at six. Press enter.", "See you at six.")
        same("See you at six, press enter.", "See you at six.")
        same("Be there in five press enter", "Be there in five.")
        same("Are you coming? Hit enter.", "Are you coming?")
        same("Press enter.", "")
        same("Sounds good, press return", "Sounds good.")
        for talk in ["To save it, press enter.", "Then you just press enter.", "Don't press enter.", "Type your name, then press enter.", "Type your password. Then press enter.", "I told you to press enter.", "If it asks, hit enter.", "Press enter to keep going.", "When you're done, press enter.", "Click the box and press enter."] { same(talk, nil) }
        var c = Choices(), mail = Place(bundle: "com.apple.mail")
        func finish(_ s: String, _ place: Place, _ want: String) { total += 1; let got = Rules.finish(s, choices: c, place: place).text; if got == want { right += 1 } else { print("DIFF finish:", got.debugDescription, "wanted", want.debugDescription) } }
        finish("Hi Sam, are you free on Friday? I'm gonna be in town. Thanks, Maya.", mail, "Hi Sam,\n\nAre you free on Friday? I'm going to be in town.\n\nThanks,\nMaya")
        finish("Hi Sam, are you free?", Place(bundle: "com.apple.Notes"), "Hi Sam, are you free?")
        finish("I gotta go. Yeah, it's kinda late.", mail, "I have to go. Yes, it's kind of late.")
        finish("I need to add a new paragraph about dogs.", Place(), "I need to add a new paragraph about dogs.")
        finish("They have a new line of shoes.", Place(), "They have a new line of shoes.")
        finish("First part. New paragraph. Second part.", Place(), "First part\n\nSecond part.")
        finish("Please go to JonahFeinberg.com.", Place(), "Please go to jonahfeinberg.com.")
        finish("JonahFeinberg.com is mine. So is Docs.JonahFeinberg.com, and Help@LumenDesk.com.", Place(), "jonahfeinberg.com is mine. So is docs.jonahfeinberg.com, and help@lumendesk.com.")
        finish("I saw Tom. Come here. The U.S. Company won.", Place(), "I saw Tom. Come here. The U.S. Company won.")
        // What's on screen can have capitals.
        let seen = SoundMatcher(["JonahFeinberg.com"]).fixed(Rules.heard("Please go to Jonah Feinberg dot com.", c, Place()))
        finish(seen, Place(), "Please go to jonahfeinberg.com.")
        mail.box = .search
        finish("Hi Sam, are you free?", mail, "Hi Sam, are you free?")
        c.styles[2].tone = .relaxed
        finish("I am here and I do not mind. Yes, it is.", Place(), "I'm here and I don't mind. Yes, it is.")
        print("spoken \(right)/\(total) right")
    }

    static let someApps = ["Google Chrome", "Safari", "Spotify", "Notes", "Messages", "Mail", "Music", "Photos", "Pages", "Calendar", "Home", "Maps", "Preview", "Discord", "Visual Studio Code", "Xcode", "System Settings", "Finder", "zoom.us", "App Store", "Canvas", "Steam", "1Password", "Terminal", "Keynote", "Books", "News"].map { Order.App(name: $0, path: "/Applications/\($0).app") }

    /// Lines of: where | what's before the cursor, tab, said, tab, what should happen. "type" means it's just words.
    /// Holds the keys down through some recordings with breaks between them. Shows when things are done, taken back and typed. Nothing really happens.
    @MainActor private static func hold(_ files: [String]) async throws {
        guard Paths.pretend("IMUTTER_HOME") != nil else { return print("Only for test copies.") }
        Settings.shared.choices.sounds = .off
        Settings.shared.choices.pausesMusic = false
        Settings.shared.choices.doesOrders = ProcessInfo.processInfo.environment["JUST_TYPE"] == nil
        Settings.shared.choices.usesNearbyText = false
        try await SpeechEngine.shared.load()
        try await LanguageModel.shared.load()
        await Cleaner.warmUp(CleanRules())
        let d = Dictation.shared, start = Date(), rest = files.filter { $0 != "click" && $0 != "early" }
        func log(_ s: String) { print(String(format: "%5.2f", Date().timeIntervalSince(start)), s) }
        var all: [Float] = [], ends: [Double] = []
        for file in rest { all += try samples(file); ends.append(Double(all.count) / 16000); all += [Float](repeating: 0, count: 16000 * 25 / 10) }
        print("words end at", ends.map { String(format: "%.2f", $0) }.joined(separator: ", "))
        nonisolated(unsafe) var at = 0
        let sound = all
        Microphone.feed = { let now = Int(Date().timeIntervalSince(start) * 16000), from = min(at, sound.count), to = min(max(now, from), sound.count); at = to; return Array(sound[from..<to]) }
        TypingField.pretend = { log("typed: \($0.isEmpty ? "(erased)" : $0)") }
        Actions.pretend = { orders in
            log("DID \(orders.map(name).joined(separator: " + "))")
            if case .sum(let sum)? = orders.last { Actions.lastSum = (sum, Date()) }
            return (.done("Did it"), { log("TOOK BACK \(orders.map(name).joined(separator: " + "))"); return true })
        }
        d.start()
        // "early" lets go right after the last word. "click" presses the button after the first break.
        let last = files.contains("early") ? ends.last! + 0.15 : Double(all.count) / 16000
        var clicked = !files.contains("click")
        while Date().timeIntervalSince(start) < last {
            if !clicked, Date().timeIntervalSince(start) > ends[0] + 2, d.notice?.button != nil { clicked = true; log("click"); d.pressNotice() }
            try? await Task.sleep(for: .milliseconds(30))
        }
        log("let go, \(d.state)")
        d.stop()
        for _ in 0..<60 { if d.state == .idle { break }; try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(300))
        log("done, \(d.state) \(d.notice?.text ?? "")")
    }

    @MainActor private static func orders(_ path: String) async throws {
        try await LanguageModel.shared.load()
        let rules = CleanRules()
        await Cleaner.warmUp(rules)
        var right = 0, total = 0, asked = 0, slowest = 0.0
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map(String.init) where !line.hasPrefix("#") {
            let part = line.components(separatedBy: "\t")
            guard part.count == 3 else { print("BAD LINE", line); continue }
            var around = Order.Around(apps: someApps)
            let place = part[0].split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            around.isBrowser = place[0].contains("browser")
            around.hasSelection = place[0].contains("selected")
            around.hasDraft = place[0].contains("draft")
            around.before = place.count > 1 ? place[1] : nil
            around.isChat = place[0].contains("messages")
            around.justDid = place[0].contains("after")
            around.hasMusic = place[0].contains("music")
            around.hasTimer = place[0].contains("timer")
            around.hasRung = place[0].contains("rung")
            // "answered 2" was a while ago, and "fresh 2" just now.
            if let m = place[0].range(of: #"(?:answered|fresh) -?[\d.]+"#, options: .regularExpression) { around.last = .init(asked: "", value: Double(place[0][m].split(separator: " ")[1])!); around.isLastFresh = place[0].contains("fresh") }
            around.commands = [Command(say: "Homework time", steps: [.init(kind: .site, what: "khanacademy.org")]), Command(say: "Lock in", steps: [.init(kind: .order, what: "full screen")]), Command(say: "Good night", steps: [.init(kind: .order, what: "pause the music")]), Command(say: "Unfinished one")]
            // A Friday, at ten past two.
            around.now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 14, minute: 10))!
            let start = Date()
            var got = "type"
            if place[0].contains("did"), let regret = Order.regrets(part[1]) { got = regret == .type ? "take back, type" : "take back" }
            else if let found = Order.read(part[1], around) { got = found.map(Self.name).joined(separator: " + ") }
            else if Order.isUnclear(part[1], around) { asked += 1; if let found = await Order.ask(part[1], around, rules) { got = found.map(Self.name).joined(separator: " + ") } }
            else if let kept = Spoken.beforeEnter(part[1], sendIt: true, pressEnter: true) { got = "send: " + kept }
            else if let maybe = Spoken.maybeEnter(part[1], sendIt: true, pressEnter: true) { asked += 1; if await Order.endsWithSending(part[1], rules) { got = "send: " + maybe.before } }
            slowest = max(slowest, Date().timeIntervalSince(start))
            total += 1
            if got == part[2] { right += 1 } else { print("DIFF [\(part[0])] \(part[1]) → \(got), wanted \(part[2])") }
        }
        // Which tab, from titles alone.
        let titles = ["Domino's | Order Pizza Online", "Inbox (12) - Gmail", "YouTube", "Khan Academy | Free Online Courses", "Humpback whale - Wikipedia", "Google Flights - Boston to Denver", "Apple"]
        for (about, want) in [("pizza", 0), ("my email", 1), ("you tube", 2), ("whales", 4), ("the plane tickets", 5), ("math lessons", 3), ("basketball scores", nil), ("Gmail", 1)] as [(String, Int?)] {
            let got = await Tabs.pick(about, titles)
            total += 1
            if got == want { right += 1 } else { print("DIFF tab about \(about) → \(got ?? -1)") }
        }
        let mine = Actions.apps()
        print("apps on this Mac: \(mine.count);", ["chrome", "settings", "notes", "finder", "vs code", "the door"].map { "\($0) = \(Order.app($0, mine)?.name ?? "none")" }.joined(separator: ", "))
        print("orders \(right)/\(total) right; model used \(asked) times, slowest \(String(format: "%.2f", slowest)) s")
    }

    private static func name(_ o: Order) -> String {
        switch o {
        case .move(let m): "\(m)"
        case .open(let a): "open " + a.name
        case .quit(let a): "quit " + (a?.name ?? "this")
        case .site(let s): "site " + s
        case .tab(let s): "tab " + s
        case .tabNumber(let n): "tab #\(n)"
        case .search(let s, let on): "search \(on ?? "here"): \(s)"
        case .sum(let a): "= " + a.text
        case .typeAnswer: "type answer"
        case .timer(let s, let label): "timer \(Int(s))" + (label.isEmpty ? "" : " " + label)
        case .stopTimer: "stop timer"
        case .timeLeft: "time left"
        case .remind(let s, let at, let hasTime): "remind [" + (at.map { d in let f = DateFormatter(); f.locale = .init(identifier: "en_US_POSIX"); f.dateFormat = hasTime ? "EEE d HH:mm" : "EEE d"; return f.string(from: d) } ?? "whenever") + "] " + s
        case .media(let m): "\(m)"
        case .volume(let v): "volume \(Int(v * 100))"
        case .click(let s): "click " + s
        case .type(let s): "type: " + s
        case .custom(let c): "mine: " + c.say
        case .transcribe: "transcribe"
        }
    }

    /// Paragraphs and formal wording for each line of a file, to read over.
    private static func shape(_ path: String) async throws {
        try await LanguageModel.shared.load()
        let rules = CleanRules()
        await Cleaner.warmUp(rules)
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map(String.init) {
            let start = Date(), long = Cleaner.splits(line) != nil, got = long ? await Cleaner.paragraphs(line, rules) : await Cleaner.formal(line, rules)
            print(long ? "PARAGRAPHS" : "FORMAL", String(format: "%.2f s", Date().timeIntervalSince(start)), long ? got.replacingOccurrences(of: "\n\n", with: "\n   ¶ ") : line + "\n   → " + got)
        }
    }

    /// What iMutter sees in the app that's in front three seconds from now. Needs Accessibility.
    /// Moves the real mouse onto the black shape, takes pictures, and clicks it. The mouse goes back after.
    @MainActor
    private static func hover(_ folder: String) async {
        Overlay.shared.begin()
        let old = CGEvent(source: nil)?.location ?? .zero, front = NSWorkspace.shared.frontmostApplication
        func shoot(_ name: String) { let p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-C", "-R", { let r = Overlay.shared.place; return "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))" }(), folder + "/" + name + ".png"]; try? p.run(); p.waitUntilExit() }
        func mouse(_ kind: CGEventType, _ at: CGPoint) { let e = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: at, mouseButton: .left); e?.setIntegerValueField(.eventSourceUserData, value: TypingField.mark); e?.post(tap: .cghidEventTap) }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        var pressed = false
        Dictation.shared.say("7.56", title: "18% of 42", button: "Type it instead", stays: true) { pressed = true }
        await wait(1)
        shoot("away")
        let spot = Overlay.shared.spot
        mouse(.mouseMoved, .init(x: spot.x - 200, y: spot.y)); await wait(0.1); mouse(.mouseMoved, spot); await wait(0.7)
        print("over:", Overlay.shared.isOver, "hand:", NSCursor.currentSystem?.image.tiffRepresentation == NSCursor.pointingHand.image.tiffRepresentation, "app in front is the same:", NSWorkspace.shared.frontmostApplication == front)
        shoot("over")
        mouse(.leftMouseDown, spot); await wait(0.15); shoot("down"); mouse(.leftMouseUp, spot); await wait(0.8)
        print("Settings open:", NSApp.windows.contains { $0.title == "iMutter settings" && $0.isVisible }, "button pressed by accident:", pressed)
        SettingsWindow.shared.close()
        front?.activate()
        await wait(0.4)
        let button = Overlay.shared.buttonSpot
        mouse(.mouseMoved, button); await wait(0.4)
        if let at = CGEvent(source: nil)?.location, abs(at.x - button.x) + abs(at.y - button.y) > 3 { print("Someone moved the mouse. Try again.") }
        mouse(.leftMouseDown, button); mouse(.leftMouseUp, button); await wait(0.5)
        print("button works:", pressed, "Settings stayed closed:", !NSApp.windows.contains { $0.title == "iMutter settings" && $0.isVisible })
        // While someone's talking, the app they're in keeps the keyboard.
        SettingsWindow.shared.show(quietly: true); await wait(0.5)
        print("quiet: open", NSApp.windows.contains { $0.title == "iMutter settings" && $0.isVisible }, "front kept:", NSWorkspace.shared.frontmostApplication == front)
        SettingsWindow.shared.close()
        mouse(.mouseMoved, old); await wait(0.3)
        print("over after leaving:", Overlay.shared.isOver)
        Dictation.shared.pressNotice()
        await wait(1)
        // DragBox (tests/DragBox.swift) has a file in the middle of its window.
        guard let box = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "DragBox" }) else { return }
        box.activate()
        await wait(0.6)
        let from = CGPoint(x: 460, y: NSScreen.screens[0].frame.maxY - 460)
        for (name, end) in [("drop", CGPoint(x: spot.x - 30, y: spot.y + 60)), ("miss", CGPoint(x: from.x + 90, y: from.y + 40))] {
            mouse(.mouseMoved, from); await wait(0.2); mouse(.leftMouseDown, from); await wait(0.2)
            for i in 1...40 { let f = Double(i) / 40; mouse(.leftMouseDragged, .init(x: from.x + (end.x - from.x) * f, y: from.y + (end.y - from.y) * f)); await wait(0.02) }
            await wait(0.7)
            shoot(name)
            // Never let go of a file over someone's own windows.
            let safe = name == "miss" || holds(end)
            if !safe { print("The shape doesn't have it. Putting it back."); for i in 1...20 { let f = Double(i) / 20; mouse(.leftMouseDragged, .init(x: end.x + (from.x - end.x) * f, y: end.y + (from.y - end.y) * f)); await wait(0.02) }; await wait(0.2) }
            mouse(.leftMouseUp, safe ? end : from)
            await wait(1.5)
            print(name + ": window open", NSApp.windows.contains { $0.title == "Transcribe" && $0.isVisible })
            NSApp.windows.first { $0.title == "Transcribe" && $0.isVisible }?.close()
            box.activate()
            await wait(0.6)
        }
        mouse(.mouseMoved, old)
    }

    /// Whether the shape is out, under the mouse, and would get what's dropped.
    @MainActor
    private static func holds(_ at: CGPoint) -> Bool {
        guard let mouse = CGEvent(source: nil)?.location else { return false }
        return Overlay.shared.isOut && Overlay.shared.place.contains(mouse) && abs(mouse.x - at.x) + abs(mouse.y - at.y) < 4
    }

    /// Says play and pause to whatever music app is open.
    @MainActor
    private static func play() async {
        // Muted, and back how it was after.
        let id = "com.apple.Music", wasMuted = Music.isMuted
        func open(_ id: String) -> Bool { NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == id } }
        func safari() -> Bool? { Actions.apps().first { $0.name == "Safari" }.map { Actions.running($0) != nil } }
        print("Spotify open:", open("com.spotify.client"), "Music open:", open(id), "playing:", Music.isAround, "Safari open:", safari() as Any)
        guard !Music.isAround else { return }
        _ = Music.setMuted(true)
        print(await Music.order(.play))
        func says() -> String { Actions.titles("com.spotify.client").first ?? "" }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        await wait(2); print("on:", says(), Music.playsNow, "Music open:", open(id))
        print(await Music.order(.play)); await wait(1.6); print("play again, still on:", says())
        print(await Music.order(.pause)); await wait(1.6); print("off:", says())
        print(await Music.order(.pause)); await wait(1.6); print("still off:", says())
        print(await Music.order(.play)); await wait(1.6); print("on:", says())
        Music.always = true
        var start = Date(); Music.pause(); print("talking, took", Date().timeIntervalSince(start)); await wait(1.6); print("off, if no call or headphones:", says())
        start = Date(); Music.resume(); print("done, took", Date().timeIntervalSince(start)); await wait(1.6); print("on:", says())
        print(await Music.order(.pause)); await wait(1.6); print("off:", says(), "Music open:", open(id))
        // A quick tap of the keys.
        _ = await Music.order(.play); await wait(1.6); Music.pause(); await wait(0.3); Music.resume(); await wait(2.5); print("on after a quick tap:", says())
        _ = await Music.order(.pause); await wait(1.6); print("off:", says())
        if !wasMuted { _ = Music.setMuted(false) }
    }

    /// Opens the menu bar's menu for three seconds, to take a picture of.
    @MainActor
    private static func menu() async {
        let menu = NSMenu()
        MenuBar.shared.menuNeedsUpdate(menu)
        let timer = Timer(timeInterval: 3, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTracking() } }
        RunLoop.main.add(timer, forMode: .common)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        try? await Task.sleep(for: .milliseconds(500))
        print("shown:", menu.popUp(positioning: nil, at: .init(x: 300, y: NSScreen.screens[0].frame.maxY - 200), in: nil))
    }

    /// Drags a real link out of the browser that's in front, or offers its video. The page has the link all over its middle.
    @MainActor
    private static func linked(_ how: String, _ side: String) async {
        Settings.shared.saves = false
        Settings.shared.choices.showsBubble = true
        Settings.shared.choices.side = .init(rawValue: side) ?? .right
        Overlay.shared.begin()
        guard let browser = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.Safari" }) else { return print("Safari isn't open") }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func mouse(_ kind: CGEventType, _ at: CGPoint) { let e = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: at, mouseButton: .left); e?.setIntegerValueField(.eventSourceUserData, value: TypingField.mark); e?.post(tap: .cghidEventTap) }
        func glide(_ kind: CGEventType, _ a: CGPoint, _ b: CGPoint) async { for i in 1...30 { let f = Double(i) / 30; mouse(kind, .init(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)); await wait(0.02) } }
        func result() async {
            for _ in 0..<60 { await wait(0.5); if [.working, .empty].contains(FileWindow.shared.model.stage) { continue }; break }
            print("  ", FileWindow.shared.model.stage, FileWindow.shared.model.name, "|", FileWindow.shared.model.text.prefix(90), "|", FileWindow.shared.model.note)
        }
        let old = CGEvent(source: nil)?.location ?? .zero, screen = NSScreen.screens[0].frame, away = CGPoint(x: screen.midX - 200, y: screen.midY)
        browser.activate()
        await wait(1)
        // Where the shape's top is, from the top of the screen.
        let down = screen.maxY - (screen.midY + 10) + 40, end = switch Settings.shared.choices.side { case .right: CGPoint(x: screen.maxX - 1, y: down); case .left: CGPoint(x: 0, y: down); case .top: CGPoint(x: screen.midX, y: 0) }
        if how == "drag" {
            let inside = switch Settings.shared.choices.side { case .right: CGPoint(x: end.x - 40, y: down); case .left: CGPoint(x: 40, y: down); case .top: CGPoint(x: end.x, y: 80) }
            mouse(.mouseMoved, away); await wait(0.2); mouse(.leftMouseDown, away); await wait(0.3)
            await glide(.leftMouseDragged, away, .init(x: away.x + (inside.x - away.x) * 0.4, y: away.y + (inside.y - away.y) * 0.4))
            print("out when far:", Overlay.shared.isOut)
            await glide(.leftMouseDragged, .init(x: away.x + (inside.x - away.x) * 0.4, y: away.y + (inside.y - away.y) * 0.4), inside); await wait(0.7)
            print("out when close:", Overlay.shared.isOut)
            await wait(0.6)
            guard holds(inside) else { print("The shape doesn't have it. Putting it back."); await glide(.leftMouseDragged, inside, away); mouse(.leftMouseUp, away); mouse(.mouseMoved, old); return }
            mouse(.leftMouseUp, inside)
            await result()
        } else {
            let start = Date(); print("page:", Tabs.address(browser)?.absoluteString ?? "none", "found in", Date().timeIntervalSince(start))
            // Only passing by.
            mouse(.mouseMoved, end); await wait(0.08); await glide(.mouseMoved, end, away); await wait(0.5)
            print("passing by:", Overlay.shared.isOffering)
            await glide(.mouseMoved, away, end); await wait(1)
            print("pushing:", Overlay.shared.isOffering)
            guard Overlay.shared.isOffering else { mouse(.mouseMoved, old); return }
            await wait(0.6)
            mouse(.mouseMoved, away); await wait(1.2); print("after leaving:", Overlay.shared.isOffering)
            await glide(.mouseMoved, away, end); await wait(1)
            let button = Overlay.shared.buttonSpot
            await glide(.mouseMoved, end, button); await wait(0.3); mouse(.leftMouseDown, button); await wait(0.05); mouse(.leftMouseUp, button)
            await result()
        }
        mouse(.mouseMoved, old)
    }

    /// Drags the size up and down like someone on the slider, for pictures of the shape while it changes.
    @MainActor
    private static func sizes(_ side: String) async {
        Settings.shared.saves = false
        Settings.shared.choices.side = .init(rawValue: side) ?? .right
        Settings.shared.choices.showsBubble = true
        Settings.shared.choices.bubbleSize = 24
        Overlay.shared.begin()
        Overlay.shared.isPreviewing = true
        try? await Task.sleep(for: .seconds(1.5))
        for i in 0..<240 { Settings.shared.choices.bubbleSize = 57 - 33 * cos(Double(i) / 240 * .pi * 6); try? await Task.sleep(for: .milliseconds(16)) }
        try? await Task.sleep(for: .milliseconds(500))
    }

    /// The permission card: follows System Settings around, and gets picked up and put back. Nothing is dropped in the list.
    @MainActor
    private static func card() async {
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func mouse(_ kind: CGEventType, _ at: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap) }
        let card = DragCard.shared, old = CGEvent(source: nil)?.location ?? .zero
        MicrophoneAccess.openSettings("Privacy_Accessibility")
        card.begin(evenIfAllowed: true)
        await wait(2.5)
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first, let window = AX.element(AX.app(app.processIdentifier), kAXMainWindowAttribute) ?? AX.element(AX.app(app.processIdentifier), kAXFocusedWindowAttribute), let start = AX.frame(window) else { return print("no Settings window") }
        func put(_ p: CGPoint) { var p = p; if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v) } }
        let screen = NSScreen.screens[0].visibleFrame
        for (name, x) in [("left", screen.minX + 10), ("right", screen.maxX - start.width - 10), ("back", start.minX)] {
            let from = AX.frame(window)?.origin ?? start.origin
            var jumps: [CGFloat] = [], last = card.place?.minX ?? 0
            for i in 1...30 { put(.init(x: from.x + (x - from.x) * CGFloat(i) / 30, y: start.minY)); await wait(0.016); let now = card.place?.minX ?? 0; jumps.append(abs(now - last)); last = now }
            await wait(0.7)
            print(name + ": Settings", AX.frame(window) ?? .zero, "card", card.place ?? .zero, card.model.arrow, "biggest step", Int(jumps.max() ?? 0))
        }
        guard let place = card.place else { return }
        let icon = CGPoint(x: place.minX + 24 + 16 + 36, y: place.midY)
        mouse(.mouseMoved, .init(x: icon.x - 3, y: icon.y)); await wait(0.2); mouse(.mouseMoved, icon); await wait(0.4)
        print("pointer", NSCursor.currentSystem?.hotSpot ?? .zero, NSCursor.currentSystem?.image.size ?? .zero, "open hand is", NSCursor.openHand.hotSpot, NSCursor.openHand.image.size, "arrow is", NSCursor.arrow.hotSpot, NSCursor.arrow.image.size)
        print("open hand:", NSCursor.currentSystem?.image.tiffRepresentation == NSCursor.openHand.image.tiffRepresentation)
        mouse(.leftMouseDown, icon); await wait(0.1)
        let begin = Date()
        for i in 1...12 { mouse(.leftMouseDragged, .init(x: icon.x + CGFloat(i) * 8, y: icon.y)); if card.model.isDragging { print("picked up after", Date().timeIntervalSince(begin)); break }; await wait(0.016) }
        for i in 1...10 { mouse(.leftMouseDragged, .init(x: icon.x + 20 + CGFloat(i) * 8, y: icon.y - 20)); await wait(0.03) }
        await wait(1.2)
        print("in hand:", card.model.isDragging)
        mouse(.leftMouseUp, .init(x: icon.x + 100, y: icon.y - 20)); await wait(1)
        print("put back:", !card.model.isDragging)
        mouse(.mouseMoved, old)
        card.hide()
        await wait(0.5)
    }

    /// The example shape comes with the On screen page, and goes away with it.
    @MainActor
    private static func preview() async {
        Settings.shared.saves = false
        Settings.shared.choices.showsBubble = true
        Windows.shared.isHidden = true
        Overlay.shared.begin()
        let s = SettingsWindow.shared
        func see(_ name: String, _ want: Bool) async { try? await Task.sleep(for: .seconds(0.9)); print(Overlay.shared.isOut == want ? "right" : "WRONG", name) }
        s.show(.bubble); await see("open on the page", true)
        s.close(); await see("closed", false)
        s.show(); await see("open again, same page", true)
        s.model.page = .sounds; await see("another page", false)
        s.model.page = .bubble; await see("back to it", true)
        s.close(); await see("closed again", false)
        s.show(.general); await see("open on another page", false)
        s.close()
    }

    /// The daily check, with a pretend clock and a pretend release (IMUTTER_FEED). Only for test copies.
    @MainActor
    private static func noon() async {
        guard Paths.pretend("IMUTTER_FEED") != nil else { return print("Only for test copies.") }
        let u = Updates.shared, saved = UserDefaults.standard, day = Calendar.current.date(from: .init(year: 2027, month: 3, day: 10, hour: 9))!
        for key in ["lastUpdateCheck", "toldAboutVersion"] { saved.removeObject(forKey: key) }
        (Settings.shared.choices.didSetup, Settings.shared.choices.checksDaily) = (true, true)
        Overlay.shared.begin()
        func at(_ hours: Double, _ name: String) async {
            u.checkDaily(now: day.addingTimeInterval(hours * 3600))
            try? await Task.sleep(for: .seconds(1.2))
            print(name + ": checked", (saved.object(forKey: "lastUpdateCheck") as? Date).map { $0.timeIntervalSince(day) / 3600 } ?? -1, "found", u.found?.version ?? "none", "says", Dictation.shared.notice?.text ?? "nothing")
            if Dictation.shared.notice != nil, let folder = ProcessInfo.processInfo.environment["IMUTTER_HOME"] { let r = Overlay.shared.place, p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", folder + "/notice.png"]; try? p.run(); p.waitUntilExit() }
            Dictation.shared.hush()
        }
        await at(0, "first start, 9:00")
        await at(2.9, "11:54")
        await at(3.01, "12:00")
        await at(5, "14:00")
        await at(26, "next day, 11:00")
        await at(31, "woke up at 16:00")
        Settings.shared.choices.checksDaily = false
        await at(60, "turned off")
        for key in ["lastUpdateCheck", "toldAboutVersion"] { saved.removeObject(forKey: key) }
    }

    /// The mouse over a page's name in Settings, and over the page itself.
    @MainActor
    private static func tabs() async {
        SettingsWindow.shared.show()
        try? await Task.sleep(for: .seconds(1))
        guard let window = NSApp.windows.first(where: { $0.title == "iMutter settings" }) else { return print("no window") }
        let old = CGEvent(source: nil)?.location ?? .zero, top = NSScreen.screens[0].frame.maxY - window.frame.maxY
        for (name, x, y) in [("tab 1", 90.0, 71.0), ("tab 2", 90.0, 105.0), ("tab 3", 90.0, 139.0), ("tab 4", 90.0, 173.0), ("tab 5", 90.0, 207.0), ("tab 6", 90.0, 255.0), ("tab 7", 90.0, 289.0), ("tab 8", 90.0, 323.0), ("tab 9", 90.0, 357.0), ("tab 10", 90.0, 405.0), ("tab 11", 90.0, 439.0), ("tab 12", 90.0, 473.0), ("tab 13", 90.0, 507.0), ("tab 14", 90.0, 541.0), ("page", 560.0, 60.0), ("tab again", 90.0, 255.0), ("gap", 90.0, 231.0)] {
            for i in 0..<5 { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .init(x: window.frame.minX + x + Double(i), y: top + y), mouseButton: .left)?.post(tap: .cghidEventTap); try? await Task.sleep(for: .milliseconds(60)) }
            try? await Task.sleep(for: .milliseconds(300))
            print(name + ": hand", NSCursor.currentSystem?.image.tiffRepresentation == NSCursor.pointingHand.image.tiffRepresentation)
        }
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: old, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    /// Who gets the tour of what's new, and that they only get it once.
    @MainActor
    private static func news() async {
        Settings.shared.saves = false
        for (name, didSetup, seen, want) in [("updated from 1.4", true, "", true), ("updated from 1.5", true, "1.5", false), ("from a later one", true, "1.10", false), ("brand new", false, "", false)] {
            (Settings.shared.choices.didSetup, Settings.shared.choices.seenVersion) = (didSetup, seen)
            let shown = SetupWindow.shared.showNews()
            try? await Task.sleep(for: .milliseconds(400))
            print(name + ":", shown, shown == want ? "right" : "WRONG")
            guard shown else { continue }
            // Goes through it with the Return key.
            for _ in 0..<(LoginItem.isOn ? 4 : 5) {
                try? await Task.sleep(for: .seconds(3.2))
                print("  page:", SetupWindow.shared.step)
                for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.postToPid(getpid()) }
            }
            try? await Task.sleep(for: .milliseconds(600))
            print("  closed itself:", !SetupWindow.shared.isOpen)
            SetupWindow.shared.close()
            print("  seen now:", Settings.shared.choices.seenVersion, "again:", SetupWindow.shared.showNews())
        }
    }

    /// The setup page's click, and dropping a file on every side.
    @MainActor
    private static func sides(_ folder: String) async {
        Settings.shared.saves = false
        Settings.shared.choices.showsBubble = true
        Overlay.shared.begin()
        let old = CGEvent(source: nil)?.location ?? .zero
        func shoot(_ name: String) { let r = Overlay.shared.place, p = Process(); p.executableURL = URL(filePath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-C", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", folder + "/" + name + ".png"]; try? p.run(); p.waitUntilExit() }
        func mouse(_ kind: CGEventType, _ at: CGPoint) { let e = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: at, mouseButton: .left); e?.setIntegerValueField(.eventSourceUserData, value: TypingField.mark); e?.post(tap: .cghidEventTap) }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func transcribe() -> NSWindow? { NSApp.windows.first { $0.title == "Transcribe" && $0.isVisible } }
        SetupWindow.shared.show(step: .click)
        await wait(1.5)
        let spot = Overlay.shared.spot
        mouse(.mouseMoved, spot); await wait(0.5); mouse(.leftMouseDown, spot); await wait(0.1); mouse(.leftMouseUp, spot); await wait(0.6)
        print("lesson done:", SetupWindow.shared.lesson.isDone, "Settings stayed closed:", !NSApp.windows.contains { $0.title == "iMutter settings" && $0.isVisible })
        SetupWindow.shared.close()
        await wait(0.8)
        guard let box = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "DragBox" }) else { return }
        let from = CGPoint(x: 460, y: NSScreen.screens[0].frame.maxY - 460)
        for side in Choices.Side.allCases {
            Settings.shared.choices.side = side
            box.activate()
            await wait(0.6)
            let screen = NSScreen.screens[0].frame, end = switch side { case .right: CGPoint(x: screen.maxX - 40, y: spot.y + 40); case .left: CGPoint(x: 40, y: spot.y + 40); case .top: CGPoint(x: screen.midX, y: 60) }
            mouse(.mouseMoved, from); await wait(0.2); mouse(.leftMouseDown, from); await wait(0.2)
            for i in 1...30 { let f = Double(i) / 30; mouse(.leftMouseDragged, .init(x: from.x + (end.x - from.x) * f, y: from.y + (end.y - from.y) * f)); await wait(0.02) }
            await wait(0.7)
            shoot("side-" + side.rawValue)
            // Never let go of a file over someone's own windows.
            let safe = holds(end)
            if !safe { print("The shape doesn't have it. Putting it back."); for i in 1...20 { let f = Double(i) / 20; mouse(.leftMouseDragged, .init(x: end.x + (from.x - end.x) * f, y: end.y + (from.y - end.y) * f)); await wait(0.02) }; await wait(0.2) }
            mouse(.leftMouseUp, safe ? end : from)
            await wait(1.5)
            print("drop on \(side.rawValue):", transcribe() != nil)
            transcribe()?.close()
            await wait(0.3)
        }
        mouse(.mouseMoved, old)
    }

    /// Says things to the assistant and really does them, but only in the test window (tests/ClickBox.swift) and only things that stay in it.
    @MainActor
    private static func act(_ said: [String]) async {
        guard Paths.pretend("IMUTTER_HOME") != nil, AX.isAllowed else { return print("Only for test copies with Accessibility.") }
        Overlay.shared.begin()
        Timers.shared.begin()
        let mine = [Command(say: "Busy bee", steps: [.init(kind: .order, what: "set a timer for 1 minute"), .init(kind: .order, what: "click save"), .init(kind: .order, what: "cancel the timer")]),
                    Command(say: "Broken bee", steps: [.init(kind: .app, what: "/Applications/Not Real.app"), .init(kind: .site, what: "not a site"), .init(kind: .order, what: "make me a sandwich"), .init(kind: .order, what: "click delete"), .init(kind: .order, what: "broken bee")])]
        if let volume = Music.volume { print("volume:", volume, "set to the same:", Music.setVolume(volume), "after:", Music.volume ?? -1) }
        print("Shortcuts found:", await Shortcuts.all().count)
        for words in said {
            if words.hasPrefix("wait ") { try? await Task.sleep(for: .seconds(Double(words.dropFirst(5)) ?? 1)); print("rung:", Timers.shared.hasRung, "running:", Timers.shared.items.map(\.title)); continue }
            for _ in 0..<20 where Actions.front?.localizedName != "ClickBox" { NSWorkspace.shared.runningApplications.first { $0.localizedName == "ClickBox" }?.activate(); try? await Task.sleep(for: .milliseconds(100)) }
            guard Actions.front?.localizedName == "ClickBox", let field = TypingField() else { print("ClickBox isn’t in front."); continue }
            let orders = Order.read(words, .init(apps: Actions.apps(), before: nil, commands: mine, justDid: true, last: Actions.lastSum?.sum, isLastFresh: true, hasTimer: !Timers.shared.items.isEmpty, hasRung: Timers.shared.hasRung)) ?? []
            let isSafe = !orders.isEmpty && orders.allSatisfy { switch $0 { case .click, .sum, .typeAnswer, .timer, .stopTimer, .timeLeft, .custom: true; default: false } }
            guard isSafe else { print("“\(words)” → not done:", orders.map(name)); continue }
            let start = Date(), (result, _) = await Actions.run(orders, field)
            print("“\(words)” →", result, String(format: "%.0f ms", Date().timeIntervalSince(start) * 1000))
        }
    }

    @MainActor
    private static func look() async {
        guard AX.isAllowed else { return print("Needs Accessibility.") }
        try? await Task.sleep(for: .seconds(3))
        guard let field = TypingField() else { return print("Nothing is in front.") }
        let start = Date(), screen = await Screen.read(field.element, pid: field.pid), middle = Date(), terms = Screen.terms(in: screen.text) + screen.owners(app: field.place.appName)
        print(field.place.appName, "site:", screen.site, "box:", screen.box, "letters:", screen.text.count, String(format: "read %.0f ms, words %.0f ms", middle.timeIntervalSince(start) * 1000, Date().timeIntervalSince(middle) * 1000))
        print(terms.joined(separator: ", "))
    }
}
