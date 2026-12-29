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
            case "parts": await parts()
            case "models": await models()
            case "remove": try await removing()
            case "stop": await stop(rest[1])
            case "launch": await launch()
            case "watching": let video = await Actions.watching(); print("allowed:", AX.isAllowed, "| watching:", video.map { $0.isFileURL ? $0.lastPathComponent : $0.host() ?? "?" } ?? "nothing")
            case "hush": await hush()
            case "quick": try await quick(Array(rest.dropFirst()))
            case "shape": try await shape(rest[1])
            case "audio": for file in rest.dropFirst() { try await audio(file) }
            case "brands": for file in rest.dropFirst() { try await brands(file) }
            case "firsts": try await firsts(rest[1], rest.count > 2 ? rest[2] : "1/1")
            case "begin": await begin()
            case "nobody": try await nobody(rest[1], live: rest.count > 2)
            case "earbuds": try await earbuds(rest[1])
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
            case "hovers": await hovers(rest.count > 1 ? pid_t(rest[1]) : nil)
            case "icon": await icon(rest.count > 1 ? pid_t(rest[1]) : nil)
            case "guess": try await guess()
            case "commands": await commands(Array(rest.dropFirst()))
            case "screens": try await screens(rest[1], rest[2], part: rest.count > 3 ? rest[3] : "1/1")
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

    /// Names that are also everyday words.
    private static func brands(_ path: String) async throws {
        try await LanguageModel.shared.load()
        let rules = CleanRules()
        _ = try await Cleaner.clean("Hello there.", rules)
        var right = 0, all = 0, times: [Double] = []
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.components(separatedBy: "\t"), said = Brands.fix(parts[0]), start = Date(), got = await Brands.settle(said, rules)
            if !Brands.unsure(said).isEmpty { times.append(Date().timeIntervalSince(start)) }
            all += 1
            if parts[1].components(separatedBy: "|").contains(got) { right += 1 } else { print("DIFF\n  want \(parts[1])\n  got  \(got)") }
        }
        times.sort()
        print("brands \(right)/\(all) right;", times.isEmpty ? "" : String(format: "asked %d times, typical %.2f s, slowest %.2f s", times.count, times[times.count / 2], times.last!))
    }

    /// A quiet room, a key's click and a microphone turning on aren't words. And a real "yeah" is.
    private static func nobody(_ folder: String, live: Bool) async throws {
        try await SpeechEngine.shared.load()
        if live {
            // The real microphone in the real room. Only says if a little noise turned into a word.
            var made = 0
            for _ in 0..<30 {
                let m = Microphone(), listener = LiveListener()
                var shown = false
                try await m.start(device: AudioDevices.inputs().first { $0.id == AudioDevices.builtIn }?.uid ?? "")
                for _ in 0..<10 { try? await Task.sleep(for: .milliseconds(150)); await listener.add(m.take()); if let h = try await listener.read(), !h.text.isEmpty { shown = shown || Phrase.matches(LiveListener.hums, h.text) } }
                m.stop()
                let end = try await listener.finish().text
                if shown || (!end.isEmpty && Phrase.matches(LiveListener.hums, end)) { made += 1 }
                try? await Task.sleep(for: .milliseconds(200))
            }
            return print("real room: made something up \(made) of 30 times")
        }
        var seed: UInt64 = 5, showed = 0, typed = 0, tried = 0, added = 0, lost = 0, spoken = 0
        func random() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / Float(1 << 24) * 2 - 1 }
        /// `db` is the room, `hiss` how dull it is. The microphone sends a blip, then nothing, then the room.
        func room(_ count: Int, db: Float, hiss: Float, click: Float, breath: Float = 0) -> [Float] {
            var low: Float = 0, s = (0..<count).map { _ in low = low * hiss + random() * (1 - hiss); return low }
            let now = (s.reduce(0) { $0 + $1 * $1 } / Float(count)).squareRoot(), want = pow(10, db / 20)
            for i in s.indices { s[i] *= want / now * (i < 160 || i > 2720 ? 1 : i < 2400 ? 0 : Float(i - 2400) / 320) }
            for i in 0..<640 where click > 0 { s[2900 + i] += random() * click * exp(-Float(i) / 110) }
            // Breathing in, and the thump of a key.
            var air: Float = 0
            for i in 0..<5600 where breath > 0 && 3600 + i < s.count { air = air * 0.7 + random() * 0.3; s[3600 + i] += air * breath * sin(Float(i) / 5600 * .pi) }
            for i in 0..<1600 where breath > 0 { s[2900 + i] += sin(Float(i) * 0.05) * breath * 0.5 * exp(-Float(i) / 260) }
            return WakeUpTest.on ? { var w = Microphone.WakeUp(); return w.pass(s) }() : s
        }
        enum WakeUpTest { static let on = ProcessInfo.processInfo.environment["HOLE"] == nil }
        func hear(_ all: [Float]) async throws -> (Bool, String) {
            let listener = LiveListener()
            var shown = false
            for at in stride(from: 0, to: all.count, by: 2400) { await listener.add(Array(all[at..<min(all.count, at + 2400)])); if let h = try await listener.read(), !h.text.isEmpty, Phrase.matches(LiveListener.hums, h.text) { shown = true } }
            return (shown, try await listener.finish().text)
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".wav") }.sorted()
        for db in [Float(-60), -55, -50, -45] { for hiss in [Float(0), 0.8, 0.95] { for (click, breath) in [(Float(0), Float(0)), (0.05, 0), (0, 0.03), (0.02, 0.1)] {
            let (shown, end) = try await hear(room(28000, db: db, hiss: hiss, click: click, breath: breath))
            tried += 1
            if shown { showed += 1 }
            if !end.isEmpty { typed += 1; print("  room \(db) \(hiss) \(click) \(breath): “\(end)”") }
            // The same room, and then someone talks.
            let raw = try samples(folder + "/" + files[tried % files.count]), from = max(0, (raw.firstIndex { abs($0) > 0.01 } ?? 0) - 160), voice = Array(raw[from...])
            let want = Phrase.words(try await SpeechEngine.shared.transcribe([Float](repeating: 0.0001, count: 4800) + voice + [Float](repeating: 0.0001, count: 8000))).map(Phrase.bare)
            for wait in [3200, 9600, 20000] {
                var all = room(wait + voice.count + 9600, db: db, hiss: hiss, click: click, breath: breath)
                let at = all.count - voice.count - 9600
                for i in voice.indices { all[at + i] += voice[i] * 0.3 }
                let got = Phrase.words(try await hear(all).1).map(Phrase.bare)
                spoken += 1
                if got.first != want.first { if got.count > want.count { added += 1 } else { lost += 1 }; print("  \(files[tried % files.count]) \(db) \(hiss) \(click) \(breath) \(wait): “\(got.joined(separator: " "))”, wanted “\(want.joined(separator: " "))”") }
            }
        } } }
        // Really said, so they stay.
        var kept = 0, real = 0
        for file in try FileManager.default.contentsOfDirectory(atPath: folder + "/../yeah").filter({ $0.hasSuffix(".wav") }).sorted() {
            let voice = try samples(folder + "/../yeah/" + file)
            for (db, loud) in [(Float(-55), Float(0.5)), (-50, 0.15), (-60, 0.04)] {
                var all = room(6400 + voice.count + 9600, db: db, hiss: 0.8, click: 0.02)
                let at = all.count - voice.count - 9600
                for i in voice.indices { all[at + i] += voice[i] * loud }
                let end = try await hear(all).1
                real += 1
                if let first = Phrase.words(end).first, Phrase.matches(LiveListener.hums, String(first)) || Phrase.bare(String(first)) == "ah" { kept += 1 } else { print("  LOST \(file) \(loud): “\(end)”") }
            }
        }
        print("really said: kept \(kept) of \(real)")
        print("nobody talking: showed something \(showed), typed something \(typed), of \(tried) | talking: extra word \(added), first word wrong \(lost), of \(spoken)")
    }

    /// Earbuds that wake up late: the Mac's microphone hears the first part, and nothing may be lost or doubled when it changes over.
    private static func earbuds(_ folder: String) async throws {
        try await SpeechEngine.shared.load()
        var right = 0, all = 0
        for file in try FileManager.default.contentsOfDirectory(atPath: folder).filter({ $0.hasSuffix(".wav") }).sorted().prefix(8) {
            let voice = [Float](repeating: 0.0001, count: 1600) + (try samples(folder + "/" + file)) + [Float](repeating: 0.0001, count: 8000), want = Phrase.words(try await SpeechEngine.shared.transcribe(voice)).map(Phrase.bare)
            for (wakes, late) in [(0.3, 0.15), (0.8, 0.2), (1.3, 0.1), (99, 0.15)] {
                let got = Microphone.pretendEarbuds(voice, wakes: wakes, late: late), words = Phrase.words(try await SpeechEngine.shared.transcribe(got)).map(Phrase.bare), off = abs(got.count - voice.count)
                all += 1
                if words == want, off < 1600 { right += 1 } else { print("DIFF awake after \(wakes): \(words.joined(separator: " ")), wanted \(want.joined(separator: " ")), \(off) samples off") }
            }
        }
        print("earbuds \(right)/\(all) right")
    }

    /// How long it takes from a key press until the microphone hears something, and what else happens in between. No sound is kept.
    @MainActor private static func begin() async {
        func ms(_ from: Date) -> String { String(format: "%.0f ms", Date().timeIntervalSince(from) * 1000) }
        for device in ["", AudioDevices.inputs().first { $0.id == AudioDevices.builtIn }?.uid ?? ""] {
            for isWarm in [false, true] {
                for _ in 0..<3 {
                    let m = Microphone(), from = Date()
                    var first = "", count = 0
                    if isWarm { m.warm(device: device); try? await Task.sleep(for: .milliseconds(120)) }
                    let opening = Task.detached { try await m.start(device: device) }
                    while Date().timeIntervalSince(from) < 1.2 {
                        let new = m.take()
                        count += new.count
                        if first.isEmpty, new.contains(where: { abs($0) > 1e-6 }) { first = ms(from) }
                        try? await Task.sleep(for: .milliseconds(2))
                    }
                    let worked = (try? await opening.value) != nil, total = Date().timeIntervalSince(from)
                    m.stop()
                    print(device.isEmpty ? "current mic" : "Mac's mic  ", isWarm ? "Fn  " : "keys", worked ? "" : "FAILED", "hears after", first.isEmpty ? "NEVER" : first, String(format: "and missed %.0f ms of %.1f s", total * 1000 - Double(count) / 16, total))
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
        // Fn + Delete: nothing may stay on.
        let m = Microphone()
        m.warm(device: "")
        try? await Task.sleep(for: .milliseconds(100))
        m.cool()
        try? await Task.sleep(for: .milliseconds(400))
        print("another shortcut:", m.take().isEmpty && m.level == 0 ? "nothing kept" : "KEPT SOME")
        for _ in 0..<3 { var from = Date(); _ = Actions.apps(); let a = ms(from); from = Date(); _ = TypingField(); let b = ms(from); from = Date(); _ = Music.isInCall; print("apps", a, "| text box", b, "| calls", ms(from)) }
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
            SetupWindow.shared.show(step: .music)
            await shoot("music")
            SetupWindow.shared.close()
            for page in [SettingsWindow.Page.privacy, .bubble, .sounds, .about] { SettingsWindow.shared.show(page); await shoot(page.rawValue) }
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
        if only == "found" {
            let model = SettingsWindow.shared.model
            for title in ["Mute my Mac while I talk", "Phrases to remember", "Things to say", "Appearance", "Uninstall iMutter"] {
                guard let item = Finder.all.first(where: { $0.title == title }) else { continue }
                SettingsWindow.shared.show(.stats)
                try? await Task.sleep(for: .milliseconds(300))
                (model.page, model.found) = (item.page, item.title)
                try? await Task.sleep(for: .milliseconds(500))
                await shoot("found-" + title.replacingOccurrences(of: " ", with: "-"))
            }
            SettingsWindow.shared.close()
            History.shared.keep("Tell Ayla I'm utter works at there house.", app: "Notes")
            if let last = History.shared.recent.first { WrongWindow.shared.show(last, wanted: "Tell Ayla iMutter works at their house."); await shoot("wrong"); WrongWindow.shared.close() }
            return
        }
        if only == "find" {
            // The page about Settings, through one round, and after the real icon is clicked.
            SetupWindow.shared.show(step: .find)
            for i in 0..<9 { await shoot("find-\(i)") }
            MenuBar.shared.menuWillOpen(NSMenu())
            try? await Task.sleep(for: .seconds(1))
            return await shoot("find-found")
        }
        if Paths.pretend("IMUTTER_HOME") != nil, ProcessInfo.processInfo.environment["MINE"] != nil { Settings.shared.choices.commands = [.init(say: "Homework time", steps: [.init(kind: .site, what: "docs.google.com"), .init(kind: .order, what: "pause the music")]), .init(say: "Movie night", steps: [.init(kind: .app, what: "/System/Applications/TV.app"), .init(kind: .order, what: "make me a sandwich")])] }
        if only != "setup" { for q in ["mute", "updates", "zebra"] { SettingsWindow.shared.show(.general); SettingsWindow.shared.model.search = q; await shoot("search-" + q) }; SettingsWindow.shared.model.search = ""; for (name, stage) in [("working", Transcriber.Stage.working), ("done", .done)] { let m = Transcriber.shared.model; (m.stage, m.name, m.doing, m.text, m.progress, m.note) = (stage, "How whales sleep", "Transcribing", "Whales sleep with half of their brain at a time. The other half stays awake, so they remember to breathe.", 0.43, stage == .done ? "Stopped at 43%, 19 words" : ""); SettingsWindow.shared.show(.transcribe); await shoot("transcribe-" + name) }; Transcriber.shared.clear(); SettingsWindow.shared.close() }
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

    /// Someone who starts talking right away, over the start sound. The first word has to survive. A folder of short recordings, and which part of them.
    private static func firsts(_ folder: String, _ part: String) async throws {
        try await SpeechEngine.shared.load()
        let split = part.split(separator: "/").compactMap { Int($0) }, files = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".wav") }.sorted()
        let sounds: [Choices.Sounds] = [.murmur, .pillow, .bubble, .marble, .halo, .velvet]
        var random = SystemRandomNumberGenerator(), right = [String: Int](), tried = 0, extra = 0
        _ = random.next()
        for (n, file) in files.enumerated() where n % split[1] == split[0] - 1 {
            let raw = try samples(folder + "/" + file), begin = raw.firstIndex { abs($0) > 0.01 } ?? 0, voice = Array(raw[max(0, begin - 160)...])
            let clean = try await SpeechEngine.shared.transcribe([Float](repeating: 0.0001, count: 4800) + voice + [Float](repeating: 0.0001, count: 8000))
            guard let first = Phrase.words(clean).first.map({ Phrase.bare($0) }) else { continue }
            for (k, sound) in sounds.enumerated() {
                guard let url = await Chime.url(.start, sound), let chime = try? samples(url.path(percentEncoded: false)) else { continue }
                for (j, (start, loud)) in [(0.12, Float(0.15)), (0.25, 0.4), (0.4, 0.25)].enumerated() {
                    // Pretend room: the sound itself, then quieter and quieter copies of it.
                    var room = [Float](repeating: 0, count: 640), seed = UInt64(n * 100 + k * 10 + j + 1)
                    room[40] = loud
                    for i in 41..<640 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; room[i] = (Float(seed >> 40) / Float(1 << 24) - 0.5) * loud * 0.35 * exp(-Float(i) / 160) }
                    let late = 1120, at = Int(start * 16000)
                    var all = (0..<(at + voice.count + 12000)).map { i in Float(sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1) * 0.0012 }
                    for i in chime.indices { for t in room.indices where room[t] != 0 && i + t + 320 < all.count { all[i + t + 320] += chime[i] * room[t] } }
                    for i in voice.indices { all[at + i] += voice[i] * 0.5 }
                    // With Fn alone, it already listens before the start sound.
                    let isWarm = ProcessInfo.processInfo.environment["WARM"] != nil, heard = isWarm ? (0..<800).map { all[all.count - 800 + $0] } + all : Array(all[late...])
                    let listener = LiveListener(chime: chime)
                    var from = 0
                    while from < heard.count { let next = min(heard.count, from + 8000); await listener.add(Array(heard[from..<next])); from = next; if from < heard.count { _ = try await listener.read() } }
                    let got = try await listener.finish().text
                    var whole = "", without = ""
                    if ProcessInfo.processInfo.environment["COMPARE"] != nil {
                    let plain = LiveListener()
                    await plain.add(Array(heard)); whole = try await plain.finish().text
                    var bare = [Float](repeating: 0.0001, count: at + voice.count + 12000); for i in voice.indices { bare[at + i] = voice[i] * 0.5 }
                    let cut = LiveListener(); await cut.add(Array(bare[late...])); without = try await cut.finish().text
                    }
                    func ok(_ s: String) -> Bool { Phrase.words(s).first.map { Phrase.bare($0) } == first }
                    tried += 1
                    right["with it taken out \(start)", default: 0] += ok(got) ? 1 : 0; right["left in \(start)", default: 0] += ok(whole) ? 1 : 0; right["never there \(start)", default: 0] += ok(without) ? 1 : 0
                    if Phrase.words(got).count > Phrase.words(clean).count { extra += 1; print("  EXTRA \(file) \(sound) \(start): “\(got)”, wanted “\(clean)”") }
                    if !ok(got) { print("  \(file) \(sound) \(start): “\(got)”, left in “\(whole)”, never there “\(without)”, wanted “\(clean)”") }
                }
            }
        }
        // The start sound by itself, or with some talking a while after it, must not turn into words.
        for (k, sound) in sounds.enumerated() where k % split[1] == split[0] - 1 || split[1] > sounds.count {
            guard let url = await Chime.url(.start, sound), let chime = try? samples(url.path(percentEncoded: false)) else { continue }
            for loud in [Float(0.05), 0.15, 0.4, 0.8] {
                for voice in [[Float](), try samples(folder + "/" + files[0])] {
                    var all = (0..<(24000 + voice.count + 12000)).map { i in Float(sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1) * 0.0012 }
                    for i in chime.indices where i + 360 < all.count { all[i + 360] += chime[i] * loud }
                    for i in voice.indices { all[24000 + i] += voice[i] * 0.5 }
                    let listener = LiveListener(chime: chime)
                    for from in stride(from: 2400, to: all.count, by: 8000) { await listener.add(Array(all[from..<min(all.count, from + 8000)])); _ = try await listener.read() }
                    let got = try await listener.finish().text
                    print("TOTAL \(voice.isEmpty ? "sound alone" : "sound, then talking") \(got.isEmpty == voice.isEmpty && Phrase.words(got).count <= 3 && !Phrase.matches(#"^\W*(mm|hm|uh|yeah|oh)"#, got) ? 1 : 0)/1")
                    if voice.isEmpty != got.isEmpty || Phrase.words(got).count > 2 { print("  ALONE \(sound) \(loud): “\(got)”") }
                }
            }
        }
        for (k, v) in right.sorted(by: { $0.key < $1.key }) { print("TOTAL", k, "\(v)/\(tried / 3)") }
        print("TOTAL extra words \(extra)/\(tried)")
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

    static let brands: [(String, String)] = [
        ("I asked chat GPT.", "I asked ChatGPT."), ("chat gpt said so", "ChatGPT said so"), ("I made it with Chat GBT.", "I made it with ChatGPT."), ("Chat with me later.", "Chat with me later."), ("the chat got long", "the chat got long"),
        ("Message me on discord.", "Message me on Discord."), ("open discord", "open Discord"), ("Join my discord server.", "Join my Discord server."), ("There was discord between them.", "There was discord between them."), ("It caused a lot of discord.", "It caused a lot of discord."), ("it's on discord", "it's on Discord"), ("Our discord is down.", "Our Discord is down."),
        ("I saw it on you tube.", "I saw it on YouTube."), ("youtube.com is down", "youtube.com is down"), ("I love tik tok and tick tok", "I love TikTok and TikTok"), ("Tick tock, says the clock.", "Tick tock, says the clock."), ("Tiktok's new thing", "TikTok's new thing"),
        ("Open cloud.", "Open Claude."), ("Ask clod about it.", "Ask Claude about it."), ("ask cloud to fix it", "ask Claude to fix it"), ("Save it to the cloud.", "Save it to the cloud."), ("We use cloud storage.", "We use cloud storage."), ("That cloud looks like a dog.", "That cloud looks like a dog."), ("I built it with cloud code.", "I built it with Claude Code."), ("I opened cloud nine.", "I opened cloud nine."),
        ("I got it at target.", "I got it at Target."), ("Our target audience is teens.", "Our target audience is teens."), ("He missed the target.", "He missed the target."), ("get to target weight", "get to target weight"), ("I went to target yesterday", "I went to target yesterday"), ("I need a target gift card", "I need a Target gift card"),
        ("I ate an apple.", "I ate an apple."), ("I got it from apple.", "I got it from Apple."), ("My apple watch died.", "My Apple Watch died."), ("Let's go to the apple store.", "Let's go to the Apple store."), ("a pie made from apple and pear", "a pie made from apple and pear"), ("apple music is good", "Apple Music is good"),
        ("Cut me some slack.", "Cut me some slack."), ("Send it in the slack channel.", "Send it in the Slack channel."), ("Post it on slack.", "Post it on Slack."), ("Zoom in on that.", "Zoom in on that."), ("The zoom link is broken.", "The Zoom link is broken."), ("Two teams of four.", "Two teams of four."), ("on teams of four", "on teams of four"), ("open word", "open Word"), ("Open word of mouth.", "Open word of mouth."), ("You excel at this.", "You excel at this."),
        ("Let's face time tonight.", "Let's face time tonight."), ("Can you face time me?", "Can you FaceTime me?"), ("I need some face time with my boss.", "I need some face time with my boss."), ("I linked in the doc.", "I linked in the doc."), ("Check my linked in profile.", "Check my LinkedIn profile."), ("I message her every day.", "I message her every day."), ("be real with me", "be real with me"),
        ("my i phone and mac book", "my iPhone and MacBook"), ("Iphone", "iPhone"), ("put it on git hub", "put it on GitHub"), ("github.com/me", "github.com/me"), ("@openai", "@openai"), ("I got mcdonald's.", "I got McDonald's."), ("chick fil a", "Chick-fil-A"), ("open what's app", "open WhatsApp"), ("What's app development like?", "What's app development like?"), ("the best buy of the year", "the best buy of the year"), ("Eat whole foods.", "Eat whole foods."),
        ("I play roblox and mine craft.", "I play Roblox and Minecraft."), ("the power on steam engines", "the power on steam engines"), ("It's on steam.", "It's on Steam."), ("a pokemon card", "a Pokémon card"), ("open google docs", "open Google Docs"), ("Spotify", "Spotify"), ("ChatGPT, Discord, YouTube.", "ChatGPT, Discord, YouTube."),
    ]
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

    /// The small decisions: settings search, remembered phrases, and which button "start the timer" is. Prints only what's wrong.
    @MainActor private static func parts() async {
        var right = 0, total = 0
        func same(_ what: String, _ got: String, _ want: String) { total += 1; if got == want { right += 1 } else { print("WRONG \(what): \(got), wanted \(want)") } }
        // Names of apps, sites and companies.
        for (said, want) in brands { same("name in “\(said)”", Brands.fix(said), want) }
        for (said, want) in brands { same("name twice in “\(said)”", Brands.fix(Brands.fix(said)), want) }
        Brands.add(apps: ["Notes", "Mail", "Home", "Preview", "Audacity", "Tailscale", "Modrinth", "Font Book", "Wispr Flow", "ProtonVPN", "Toast"])
        for (said, want) in [("open tailscale", "open Tailscale"), ("the wispr flow app", "the Wispr Flow app"), ("I took notes about toast at home.", "I took notes about toast at home."), ("open proton vpn", "open ProtonVPN"), ("use protonvpn", "use ProtonVPN")] { same("installed “\(said)”", Brands.fix(said), want) }
        for (fuller, text, want) in [("Open Claude.", "Claude.", true), ("Open clod", "Claude.", true), ("Undo.", "Do.", true), ("Mm-hmm. Hello there.", "Hello there.", false), ("Yeah, open Claude.", "Open Claude.", false), ("Hello there.", "Hello there.", false), ("The big red dog ran.", "See you at eight.", false), ("Are you coming tonight?", "Coming tonight.", true)] { same("first word of “\(fuller)”", "\(LiveListener.hasFirstWord(fuller, text))", "\(want)") }
        for (typed, want) in [("mute", "Mute my Mac while I talk"), ("updates", "Updates"), ("dark mode", "Appearance"), ("microphone", "Microphone"), ("mic", "Microphone"), ("transcribe", "Transcribe a file or link"), ("youtube", "Transcribe a file or link"), ("hotkey", "Talk"), ("how do i turn off the sounds", "Sounds"), ("emojis", "none"), ("login", "Open at login"), ("startup", "Open at login"), ("phrase", "Phrases to remember"), ("micropone", "Microphone"), ("ram", "Unload when idle"), ("zebra", "none"), ("the", "any"), ("   ", "none"), ("send it", "“Send it” sends it"), ("um", "Filler words")] {
            let got = Finder.find(typed).first?.title ?? "none"
            same("search “\(typed)”", want == "any" && got != "none" ? "any" : got, want)
        }
        same("search titles", "\(Set(Finder.all.map(\.id)).count)", "\(Finder.all.count)")
        for (old, new, want) in [("I like there house.", "I like their house.", "there house>their house"), ("Tell Ayla I'm utter works.", "Tell Ayla iMutter works.", "I'm utter>iMutter"), ("Send it to the pea are team.", "Send it to the PR team.", "pea are>PR"), ("Hello there.", "Hello there!", ""), ("I want pizza.", "I want pizza and soup.", ""), ("Go to the store now.", "Go to the store.", ""),
                                 ("We use get hub a lot.", "We use GitHub a lot.", "get hub>GitHub"), ("Their here.", "They're here.", "their here>they're here"), ("Yes", "No", ""), ("Meet me at the bored walk at noon, ok?", "Meet me at the boardwalk at noon, ok?", "bored walk>boardwalk"), ("I pushed it to github today.", "I pushed it to GitHub today.", "github today>GitHub today")] {
            same("changes in “\(old)”", Phrases.changes(from: old, to: new).map { $0.heard + ">" + $0.meant }.joined(separator: " | "), want)
        }
        let known = [("there house", "their house"), ("I'm utter", "iMutter"), ("ann", "Mary Ann"), ("pea are", "PR"), ("C plus plus", "C++"), ("a", "b")].map { KnownPhrase(heard: $0.0, meant: $0.1) }.dropLast()
        for (said, want) in [("There house is big.", "Their house is big."), ("I like there house and there houses.", "I like their house and there houses."), ("I’m utter is on.", "iMutter is on."), ("Ask Ann.", "Ask Mary Ann."), ("Ask Mary Ann.", "Ask Mary Ann."), ("The pea, are team", "The PR team"), ("I know C plus plus.", "I know C++."), ("Annie ran.", "Annie ran."), ("Email ann@x.com", "Email ann@x.com"), ("", "")] {
            let once = Phrases.fix(said, Array(known))
            same("fix “\(said)”", once, want)
            same("fix twice “\(said)”", Phrases.fix(once, Array(known)), want)
        }
        for (old, new, raw, want) in [("I need to bye milk.", "I need to buy milk.", "", true), ("I like there house.", "I like their house.", "", true), ("Tell Sara I said hi.", "Tell Sarah I said hi.", "", true), ("Send it to the pea are team.", "Send it to the PR team.", "", true), ("We use get hub a lot.", "We use GitHub a lot.", "", true), ("Meet me at the bored walk at noon.", "Meet me at the boardwalk at noon.", "", true),
                                      ("See you Tuesday at noon.", "See you Thursday at noon.", "", false), ("I'll be there at 5 pm.", "I'll be there at 6 pm.", "", false), ("Meet me at the house.", "Meet me at the school.", "", false), ("That's really good work.", "That's great work.", "", false), ("Can you send me the file?", "Can you email me the file?", "", false), ("I love it", "I like it", "", false), ("The meeting is good.", "The meeting is bad.", "", false), ("I can go.", "I can't go.", "", false), ("I run every day.", "I ran every day.", "", false), ("It's on Monday.", "It's in Monday.", "", false),
                                      ("I need to bye milk.", "I need to buy milk.", "I need to buy milk", false)] {
            same("remembers “\(old)” to “\(new)”", "\(Phrases.changes(from: old, to: new).contains { Phrases.wasMisheard($0, raw: raw.isEmpty ? old : raw) })", "\(want)")
        }
        var list: [KnownPhrase] = []
        for (a, b) in [("x one", "y one"), ("X one", "z one"), ("z one", "X one")] { Phrases.add(.init(heard: a, meant: b), to: &list) }
        same("adding", list.map { $0.heard + ">" + $0.meant }.joined(separator: " | "), "z one>X one")

        typealias Seen = Clicker.Seen
        func box(_ x: CGFloat, _ y: CGFloat) -> CGRect { .init(x: x, y: y, width: 80, height: 30) }
        func b(_ name: String, _ x: CGFloat = 0, _ y: CGFloat = 0) -> Seen { Seen(names: [name], role: "AXButton", frame: box(x, y)) }
        func t(_ name: String, _ x: CGFloat = 0, _ y: CGFloat = 0) -> Seen { Seen(names: [name], role: "AXStaticText", frame: box(x, y)) }
        func s(_ name: String, _ on: Bool) -> Seen { Seen(names: [name], role: "AXCheckBox", frame: box(0, 0), isOn: on) }
        let cases: [(String, [Seen], [Seen], String?, String)] = [
            ("start the timer", [b("Cancel"), b("Start")], [t("Timer")], nil, "Start"), ("Start the timer.", [b("START"), b("RESET")], [t("5 Minute Timer - Google Search")], nil, "START"), ("start timer", [b("Start Timer"), b("Start")], [], nil, "Start Timer"),
            ("start the timer", [b("Start/Pause"), b("Reset")], [t("Online timer")], "", "Start/Pause"), ("start the timer", [b("Start")], [], nil, "Start"), ("start the timer", [b("Start")], [], "", "nothing"), ("start the timer", [b("Start")], [t("Timer")], "Dear Bob,", "words"),
            ("start the timer", [b("Start", 0, 0), b("Start", 0, 400)], [t("Timer", 0, 40), t("Stopwatch", 0, 440)], nil, "Start 0"), ("start the stopwatch", [b("Start", 0, 0), b("Start", 0, 400)], [t("Timer", 0, 40), t("Stopwatch", 0, 440)], nil, "Start 400"), ("start the timer", [b("Start", 0, 0), b("Start", 0, 400)], [], nil, "nothing"),
            ("pause the timer", [b("Pause"), b("Stop")], [t("Timer")], nil, "Pause"), ("stop the stopwatch", [b("Lap"), b("Stop")], [t("Stopwatch")], nil, "Stop"), ("reset the timer", [b("Reset"), b("Reset all settings")], [t("Timer")], nil, "Reset"), ("skip the ad", [b("Skip Ads"), b("Next")], [], nil, "Skip Ads"), ("join the meeting", [b("Join now"), b("Present")], [t("Meeting")], nil, "Join now"),
            ("start the quiz", [b("Start Quiz"), b("Back")], [], "", "Start Quiz"), ("start the free trial", [b("Start free trial")], [], nil, "nothing"), ("add to cart", [b("Add to cart")], [], nil, "words"), ("start checkout", [b("Start checkout")], [], nil, "nothing"), ("sign in", [b("Log in")], [], nil, "Log in"),
            ("turn on dark mode", [s("Dark mode", false), s("Sounds", true)], [], nil, "Dark mode"), ("turn the sounds off", [s("Dark mode", false), s("Sounds", true)], [], nil, "Sounds"), ("turn off the oven", [s("Dark mode", false)], [], nil, "nothing"),
            ("start the car when you get there", [b("Start")], [t("car")], nil, "words"), ("I started the timer", [b("Start")], [t("Timer")], nil, "words"), ("delete the timer", [b("Delete")], [t("Timer")], nil, "words"), ("start", [b("Start")], [], nil, "Start"), ("start the oven", [b("Start")], [t("Kitchen timer")], nil, "nothing"), ("start", [b("Start")], [], "", "words"), ("roll the dice", [b("Roll")], [t("Dice roller")], nil, "Roll"),
        ]
        for (said, all, loose, before, want) in cases {
            guard let press = Order.press(said, .init(before: before)) else { same("press “\(said)”", "words", want); continue }
            let i = Clicker.choose(press, all, loose)
            same("press “\(said)”", i.map { all[$0].names[0] + (want.hasSuffix("0") ? " \(Int(all[$0].frame.minY))" : "") } ?? "nothing", want)
        }
        for (said, want) in [("Press liked videos.", "liked videos"), ("press the like button", "like button"), ("Hit add to queue", "add to queue"), ("Can you press the subscriptions tab, please?", "subscriptions tab"), ("open history", "history"), ("go to my library", "library"), ("Press it.", "none"), ("Press the button when you get there.", "none"), ("I pressed the button.", "none"), ("Go to bed if you're tired.", "none"), ("Press on.", "none"), ("Hit me up.", "none")] {
            same("named “\(said)”", Order.named(said, .init())?.name ?? "none", want)
        }
        for (said, names, want) in [("liked videos", ["Liked videos"], 100), ("like button", ["like this video along with 1,234,567 other people"], 70), ("like", ["Liked videos"], 0), ("like", ["Dislike this video"], 0), ("issue", ["Issues"], 66), ("subscriptions", ["Subscriptions"], 100)] {
            let bare = said.replacingOccurrences(of: " button", with: ""), got = Clicker.names(names, bare)
            same("name “\(said)” in \(names)", want == 70 ? "\(got >= 70 && got < 90)" : "\(got)", want == 70 ? "true" : "\(want)")
        }
        // Anything that costs money or can't be undone needs its whole name, however long that is.
        for (said, name, role, want) in [("confirm", "Confirm and pay $12.99 for your plan today", "AXButton", false), ("pay", "Place your order and pay with Visa ending in 1234", "AXButton", false), ("my account", "Yes, permanently delete my account and all my data", "AXButton", false), ("my account", "Yes, permanently delete my account and all my data", "AXLink", false), ("don't", "Don't Save", "AXButton", false), ("move", "Move to Bin", "AXButton", false), ("start free", "Start free trial", "AXButton", false), ("check out", "Proceed to check out", "AXButton", false), ("don't save", "Don’t Save", "AXButton", true), ("move to bin", "Move to Bin", "AXButton", true), ("confirm and pay $12.99 for your plan today", "Confirm and pay $12.99 for your plan today", "AXButton", true),
                                         ("house video", "How to buy your first house without losing your mind", "AXLink", true), ("blog", "Check out our blog", "AXLink", true), ("comment", "Leave a comment", "AXButton", true)] {
            let got = max(Clicker.names([name], said, role), Clicker.names([name], said.replacingOccurrences(of: " video", with: ""), role))
            same("“\(said)” for \(name) \(got)", "\(got >= 50)", "\(want)")
        }
        for (code, want) in [("modes_car btn-check", "modes car"), ("undoButton button iconButton small", "undo"), ("_NS:123", ""), ("xs:p-2 z-40", ""), ("css-1x2y3z", "")] { same("hint", Clicker.hint([code]), want) }
        // Real names from YouTube.
        for (name, want) in [("like this video along with 20,215,750 other people", "Like this video"), ("like this video along with 58 thousand other people", "Like this video"), ("Full screen (f)", "Full screen"), ("Next (SHIFT+n)", "Next"), ("What's The Worst Day in History? 12 minutes, 54 seconds", "What's The Worst Day in History?"), ("I Got Addicted to Vaping on Purpose, Then Quit... 31 minutes", "I Got Addicted to Vaping on Purpose, Then Quit..."), ("Save", "Save"), ("30 minutes", "30 minutes"), ("Show View Options", "Show View Options"), ("More options", "More options"), ("Night Shift", "Night Shift"), ("Open Cmd+O", "Open"), ("Swap languages (Cmd+Shift+S)", "Swap languages"), ("Open File (cmd+o)", "Open File"), ("Help ?", "Help"), ("Search [ctrl-option-f]", "Search"), ("Copy ⌘C", "Copy")] { same("tidy", Clicker.tidy(name), want) }
        let tube = ["Guide", "Search", "Search with your voice", "Settings", "Home", "Shorts", "Subscriptions", "More", "Pause (k)", "Mute (m)", "Autoplay is on", "Subtitles/closed captions (c)", "Theater mode (t)", "Full screen (f)", "Subscribe to jawed.", "Current setting is personalized notifications. Tap to change your notification setting for jawed", "like this video along with 20,215,750 other people", "Dislike this video", "Share", "Save to playlist", "More actions", "Notifications", "Marvel Bloopers So Funny They Had to STOP FILMING 19 minutes", "What's The Worst Day in History? 12 minutes, 54 seconds", "Why Movies Don't Feel Real Anymore 7 minutes, 10 seconds", "Remember Ryan’s World? His Parents Replaced Him Now. 18 minutes"]
        for (said, want) in [("like button", "Like"), ("thumbs up", "Like"), ("thumbs up button", "Like"), ("thumbs down", "Dislike"), ("bell", "Notifications"), ("bell icon", "Notifications"), ("gear", "Settings"), ("theater mode", "Theater"), ("full screen", "Full"), ("captions", "Subtitles"), ("subtitles", "Subtitles"), ("three dots", "More actions"), ("save this video", "Save"), ("worst day video", "What's"), ("marvel one", "Marvel"), ("marvel bloopers", "Marvel"), ("video about movies", "Why"), ("Ryan's World", "Remember"), ("share", "Share"), ("like", "Like"), ("autoplay", "Autoplay"), ("subscriptions tab", "Subscriptions"), ("garage door", "none"), ("the brakes", "none"), ("subscribe", "unsure")] {
            let short = said.replacingOccurrences(of: #" (?:button|tab)$"#, with: "", options: .regularExpression), all = tube.map { max(Clicker.names([$0], said), Clicker.names([$0], short)) }, top = all.max()!
            let got = top < 40 ? "none" : top < 50 ? "unsure" : Clicker.tidy(tube[all.firstIndex(of: top)!])
            same("YouTube “\(said)” \(top)", got.hasPrefix(want) ? want : got, want)
        }
        func link(_ name: String, _ y: CGFloat, _ x: CGFloat = 0, title: Bool = false) -> Seen { Seen(names: [name], role: "AXLink", frame: box(x, y), isTitle: title) }
        let videos = [link("19:03", 90), link("Whales, up close 3 minutes", 300), link("Best Bread Ever 12 minutes, 54 seconds", 100), link("Best Bread Ever 12 minutes, 54 seconds", 101), link("Learn more", 20), link("Boats 1 hour", 500)], results = [link("Images", 10), link("Whale - Wikipedia", 100, title: true), link("All about whales", 200, title: true)]
        for (said, all, want) in [("first video", videos, "Best Bread Ever 12 minutes, 54 seconds"), ("second video", videos, "Whales, up close 3 minutes"), ("the third one", videos, "Boats 1 hour"), ("last video", videos, "Boats 1 hour"), ("fourth video", videos, "none"), ("first result", results, "Whale - Wikipedia"), ("second link", results, "All about whales"), ("first name", results, "no count")] {
            same("count “\(said)”", Clicker.count(said).map { n, kind in Clicker.nth(n, kind, all).map { all[$0].names[0] } ?? "none" } ?? "no count", want)
        }
        for (names, back, want) in [(["Guide", "Previous video", "Next video"], false, "Next video"), (["Guide", "Previous video", "Next video"], true, "Previous video"), (["Play (k)", "Next (SHIFT+n)"], false, "Next (SHIFT+n)"), (["Next steps", "Play (k)"], false, "none")] { let all = names.map { b($0) }; same("step", Clicker.step(back, all).map { all[$0].names[0] } ?? "none", want) }
        for (said, before, want) in [("Like this video.", nil, "Like this video"), ("Save this video", nil, "Save this video"), ("Take out the trash.", nil, "just a name"), ("Archive this.", nil, "just a name"), ("Like this video.", "", "none"), ("I like this video.", nil, "none")] as [(String, String?, String)] { same("wanted “\(said)”", Order.wanted(said, .init(before: before)).map { $0.isAction ? $0.name : "just a name" } ?? "none", want) }
        func u(_ name: String, _ role: String) -> Seen { Seen(names: [name], role: role, frame: box(0, 0)) }
        // The page Google Docs opens with. Its tiles are only words to a Mac.
        let docs = ["Start a new document", "Recent documents", "Blank document", "Letter", "Resume", "Report", "Whale essay"].map { u($0, "AXStaticText") } + ["Main menu", "Template gallery", "Open file picker", "Owned by anyone", "Sort options", "Hide all templates"].map { u($0, "AXButton") }
        for (said, want) in [("new document", "Blank document"), ("create a new document", "Blank document"), ("new doc", "Blank document"), ("letter", "Letter"), ("template gallery", "Template gallery"), ("whale essay", "Whale essay"), ("new spreadsheet", "none")] {
            same("Google Docs “\(said)”", await Clicker.decide(said, docs).map { docs[$0.0].names[0] } ?? "none", want)
        }
        same("skip the ad", Clicker.choose(Order.press("skip the ad", .init())!, [b("Skip"), b("Skip navigation")], []).map { "\($0)" } ?? "none", "0")
        Drops.shared.begin()
        for (name, want) in [(NSMenu.didBeginTrackingNotification, false), (NSMenu.didEndTrackingNotification, true)] { NotificationCenter.default.post(name: name, object: nil); same("mouse watched, \(name.rawValue)", "\(Drops.shared.isWatching)", "\(want)") }
        same("press in a chat", Order.press("start the timer", .init(isChat: true)) == nil ? "words" : "press", "words")
        print("\(right)/\(total) right;")
    }

    /// Removes the models of a test copy, one while it's loaded.
    @MainActor private static func removing() async throws {
        guard Paths.pretend("IMUTTER_HOME") != nil else { return print("Only for test copies.") }
        let d = Downloads.shared
        print("before: speech \(d.speech), language \(d.language), \(Uninstall.size ?? "nothing")")
        try await SpeechEngine.shared.load()
        await d.removeLanguage()
        print("one: speech \(d.speech), language \(d.language), \(Uninstall.size ?? "nothing")")
        await d.removeAll()
        print("all: speech \(d.speech), language \(d.language), \(Uninstall.size ?? "nothing"), loaded: \(await SpeechEngine.shared.isLoaded)")
    }

    /// Finds models another app has. The test makes small pretend ones.
    @MainActor private static func models() async {
        guard Paths.pretend("IMUTTER_ELSEWHERE") != nil else { return print("Only for test copies.") }
        print("before: speech \(Downloads.shared.speech), language \(Downloads.shared.language)")
        async let looking: Void = Downloads.shared.findModels()
        try? await Task.sleep(for: .milliseconds(1))
        print("while: \(Downloads.shared.language)")
        _ = await looking
        print("after: speech \(Downloads.shared.speech), language \(Downloads.shared.language)", (try? FileManager.default.contentsOfDirectory(atPath: Paths.language.path)) ?? [])
    }

    /// The update check when iMutter opens, and the one in the menu bar, with a pretend release.
    @MainActor private static func launch() async {
        guard Paths.pretend("IMUTTER_FEED") != nil else { return print("Only for test copies.") }
        Settings.shared.saves = false
        (Settings.shared.choices.didSetup, Settings.shared.choices.checksDaily) = (true, true)
        func says() -> String { Dictation.shared.notice.map { "\($0.text) [\($0.button ?? "-")]" } ?? "nothing" }
        Updates.shared.checkAtLaunch()
        try? await Task.sleep(for: .seconds(4))
        print("opened: says", says(), "| found", Updates.shared.found?.version ?? "none")
        Dictation.shared.hush()
        Updates.shared.checkNow()
        try? await Task.sleep(for: .seconds(2))
        print("menu bar: says", says())
        Dictation.shared.hush()
        Settings.shared.choices.checksDaily = false
        Updates.shared.checkAtLaunch()
        try? await Task.sleep(for: .seconds(4))
        print("turned off: says", says())
    }

    /// Stops a file halfway. The text so far has to stay, and nothing may change after.
    @MainActor private static func stop(_ path: String) async {
        Windows.shared.isHidden = true
        let t = Transcriber.shared, url = URL(filePath: path)
        for wait in [0, 1] {
            t.show(url)
            for _ in 0..<600 { if wait == 0 || !t.model.text.isEmpty { break }; try? await Task.sleep(for: .milliseconds(20)) }
            t.stop()
            let then = (t.model.text.count, t.model.stage)
            try? await Task.sleep(for: .seconds(3))
            print(wait == 0 ? "right away:" : "halfway:", then, t.model.note, "| later:", t.model.text.count, t.model.stage, "working:", t.isWorking)
        }
        t.show(url)
        for _ in 0..<1500 { if !t.isWorking { break }; try? await Task.sleep(for: .milliseconds(20)) }
        print("all of it:", t.model.text.count, t.model.stage, t.model.note)
    }

    /// Turns the Mac's sound off and on again, and shows that it's how it was.
    @MainActor private static func hush() async {
        guard Paths.pretend("IMUTTER_HOME") != nil else { return print("Only for test copies.") }
        func now() -> String { "volume \(Music.volume.map { String(format: "%.3f", $0) } ?? "?"), muted \(Music.isMuted), out of \(Music.outputName)" }
        print("before:", now()); Hush.begin(after: 0); try? await Task.sleep(for: .milliseconds(300)); print("while: ", now())
        Hush.end(); try? await Task.sleep(for: .milliseconds(300)); print("after: ", now())
    }

    /// Fast talking, quick taps and starting again too soon. Steps: a file to say, "down", "up", "tap", "esc", or a wait in milliseconds. Every word has to end up somewhere.
    @MainActor private static func quick(_ steps: [String]) async throws {
        guard Paths.pretend("IMUTTER_HOME") != nil else { return print("Only for test copies.") }
        Settings.shared.saves = false
        Settings.shared.choices = Choices()
        Settings.shared.choices.sounds = ProcessInfo.processInfo.environment["CHIME"] == nil ? .off : .murmur
        Settings.shared.choices.pausesMusic = false
        Settings.shared.choices.usesNearbyText = false
        try await SpeechEngine.shared.load()
        try await LanguageModel.shared.load()
        await Cleaner.warmUp(CleanRules())
        let d = Dictation.shared, start = Date()
        func log(_ s: String) { print(String(format: "%5.2f", Date().timeIntervalSince(start)), s) }
        nonisolated(unsafe) var sound: [Float] = [], at = 0
        // The sound only comes at the speed it's said, like from a real microphone.
        func now() -> Int { Int(Date().timeIntervalSince(start) * 16000) }
        Microphone.feed = { let to = Int(Date().timeIntervalSince(start) * 16000); if sound.count < to { sound += [Float](repeating: 0.0001, count: to - sound.count) }; defer { at = max(at, to) }; return at < to ? Array(sound[at..<to]) : [] }
        TypingField.pretend = { log("typed: \($0.isEmpty ? "(erased)" : $0)") }
        Actions.pretend = { orders in log("DID \(orders.map(name).joined(separator: " + "))"); return (.done("Did it"), { log("TOOK BACK"); return true }) }
        for step in steps {
            switch step {
            case "down": log("down (\(d.state))"); d.start()
            case "up": log("up (\(d.state))"); d.stop()
            case "tap": log("tap (\(d.state))"); d.start(); try? await Task.sleep(for: .milliseconds(100)); d.tapped()
            case "esc": log("escape (\(d.state))"); d.cancel()
            case "press": log("button: \(d.notice?.button ?? "none")"); d.pressNotice()
            case "idle": for _ in 0..<100 { if d.state == .idle { break }; try? await Task.sleep(for: .milliseconds(50)) }; try? await Task.sleep(for: .milliseconds(200)); log("\(d.state), says: \(d.notice.map { "\($0.text) [\($0.button ?? "-")]" } ?? "nothing")")
            default:
                if let wait = Double(step) { try? await Task.sleep(for: .milliseconds(Int(wait))); continue }
                let part = try samples(step), from = now()
                if sound.count < from { sound += [Float](repeating: 0.0001, count: from - sound.count) }
                sound += part
                // "+file" goes on without waiting for the end.
                try? await Task.sleep(for: .seconds(Double(part.count) / 16000))
            }
        }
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
            around.isTranscribing = place[0].contains("transcribing")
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
        case .stopTranscribing: "stop transcribing"
        case .press(let p): "press " + p.said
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
            print(name + ": window open", NSApp.windows.contains { $0.title == "iMutter settings" && $0.isVisible && SettingsWindow.shared.model.page == .transcribe })
            NSApp.windows.first { $0.title == "iMutter settings" && $0.isVisible && SettingsWindow.shared.model.page == .transcribe }?.close()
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
        func time(_ name: String, _ run: () -> Void) { var all: [String] = []; for _ in 0..<4 { let from = CACurrentMediaTime(); run(); all.append(String(format: "%.1f", (CACurrentMediaTime() - from) * 1000)) }; print(name + ":", all.joined(separator: " "), "ms") }
        time("history") { _ = History.shared.recent.count }
        time("accessibility") { _ = AX.isAllowed }
        time("microphone allowed") { _ = MicrophoneAccess.isAllowed }
        time("microphones") { _ = AudioDevices.inputs() }
        time("symbols") { for name in ["mic", "pencil", "quote.opening", "clock", "gearshape"] { _ = NSImage(systemSymbolName: name, accessibilityDescription: nil) } }
        time("whole menu") { MenuBar.shared.menuNeedsUpdate(menu) }
        time("size") { _ = menu.size }
        // How long the app is stuck at a time while it's open.
        nonisolated(unsafe) var last = CACurrentMediaTime(), worst = 0.0, opened = 0.0
        let beat = Timer(timeInterval: 0.01, repeats: true) { _ in let now = CACurrentMediaTime(); if opened > 0 { worst = max(worst, now - last) }; last = now }
        RunLoop.main.add(beat, forMode: .common)
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: menu, queue: nil) { _ in opened = CACurrentMediaTime(); last = opened }
        defer { print(String(format: "longest wait while open: %.0f ms", worst * 1000)) }
        let timer = Timer(timeInterval: 3, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTracking() } }
        RunLoop.main.add(timer, forMode: .common)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        try? await Task.sleep(for: .milliseconds(500))
        print("shown:", menu.popUp(positioning: nil, at: .init(x: 300, y: NSScreen.screens[0].frame.maxY - 200), in: nil))
    }

    /// The menus of some apps, as .json, for `screens`. Only the menus' own words: nothing from recent files, windows or history.
    @MainActor private static func commands(_ bundles: [String]) {
        guard AX.isAllowed else { return print("Needs Accessibility.") }
        for bundle in bundles {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { print("\(bundle) isn’t open."); continue }
            let names = Clicker.commandNames(app.processIdentifier)
            print("JSON\t\(bundle.components(separatedBy: ".").last!)\t" + String(data: try! JSONSerialization.data(withJSONObject: names.map { ["role": "AXMenuItem", "names": [$0]] }), encoding: .utf8)!)
        }
    }

    /// Names from real pages and apps, and what people would say to them. A folder of .json files, then a file of lines: page, words, wanted name or "none".
    private static func screens(_ folder: String, _ path: String, part: String) async throws {
        struct Thing: Decodable { var role: String, names: [String], id: String? }
        try await LanguageModel.shared.load()
        let turn = part.split(separator: "/").compactMap { Int($0) }
        var right = 0, total = 0, wrong = 0, slowest = 0.0, pages: [String: [Clicker.Seen]] = [:]
        for (n, line) in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").enumerated() where n % turn[1] == turn[0] - 1 {
            let p = line.components(separatedBy: "\t"), page = p[0]
            if pages[page] == nil {
                let things = try JSONDecoder().decode([Thing].self, from: Data(contentsOf: URL(filePath: folder + "/" + page + ".json")))
                pages[page] = things.enumerated().map { i, t in .init(names: t.names.isEmpty ? [Clicker.hint([t.id])].filter { !$0.isEmpty } : t.names, role: t.role, frame: .init(x: 0, y: i * 30, width: 50, height: 20), isCommand: t.role == "AXMenuItem") }
            }
            let all = pages[page]!, start = Date(), named = Order.named(p[1], .init()), name = named?.name ?? Order.wanted(p[1], .init())?.name
            var got: Int?, how = "name"
            if let name {
                if let (i, score) = await Clicker.decide(name, all) { got = score < 50 ? nil : i }
                if got == nil, named != nil || Order.wanted(p[1], .init())?.isAction == true { got = await Clicker.guess(name, all, strictly: named == nil); how = "guess" }
            } else { how = "not an order" }
            slowest = max(slowest, Date().timeIntervalSince(start)); total += 1
            let answer = got.map { all[$0].names[0] } ?? "none"
            if p[2].split(separator: "|").contains(where: { w in got == nil ? w == "none" : all[got!].names.contains { $0.lowercased().contains(w.lowercased()) } }) { right += 1 } else { if got != nil { wrong += 1 }; print("DIFF [\(page)] \(p[1]) → \(answer.prefix(60)) (\(how)), wanted \(p[2])") }
        }
        print("screens \(right)/\(total) right, \(wrong) clicked the wrong thing, slowest", String(format: "%.2f s", slowest))
    }

    /// What the model picks when nothing on the screen has that name.
    private static func guess() async throws {
        try await LanguageModel.shared.load()
        let tube = ["Guide", "YouTube Home", "Search", "Search with your voice", "Create", "Notifications", "Home", "Shorts", "Subscriptions", "You", "History", "Playlists", "Watch later", "Liked videos", "Your videos", "Settings", "Help", "like this video along with 12,345 other people", "Dislike this video", "Save", "Next (SHIFT+n)", "Full screen (f)", "Theater mode (t)", "Whale sounds for sleeping, 3 hours"]
        let mail = ["Compose", "Inbox", "Starred", "Snoozed", "Drafts", "Archive", "Mark as unread", "Older", "Newer", "Attach files", "Main menu"]
        var right = 0, total = 0, slowest = 0.0
        for (said, names, want) in [("the thumbs up", tube, "like this video"), ("the thumbs down button", tube, "Dislike"), ("the videos I liked", tube, "Liked videos"), ("the stuff I watched before", tube, "History"), ("my saved for later videos", tube, "Watch later"), ("the bell", tube, "Notifications"), ("make it wider", tube, "Theater"), ("the whale one", tube, "Whale"), ("write a new email", mail, "Compose"), ("the paper clip", mail, "Attach"), ("the pizza", tube, "none"), ("the garage door button", mail, "none"), ("the issue", mail, "none"), ("the brakes", tube, "none"), ("dark mode", mail, "none"), ("my luck", tube, "none"), ("like this video", tube, "like this"), ("make the video bigger", tube, "Full|Theater"), ("put it in full screen", tube, "Full"), ("show me what I watched", tube, "History"), ("see my playlists", tube, "Playlists"), ("add a file", mail, "Attach"), ("make dinner", tube, "none"), ("find my keys", mail, "none")] {
            let from = Date(), got = await Clicker.pick(said, names).map { names[$0] } ?? "none"
            slowest = max(slowest, Date().timeIntervalSince(from)); total += 1
            if want.split(separator: "|").contains(where: { got.hasPrefix($0) }) { right += 1 } else { print("DIFF “\(said)” → \(got), wanted \(want)") }
        }
        func page(_ all: [String]) -> [Clicker.Seen] { all.enumerated().map { .init(names: [$1], role: "AXButton", frame: .init(x: 0, y: $0 * 30, width: 50, height: 20)) } }
        let shop = page(["Home", "Cart", "Edit address", "Place your order and pay with Visa ending in 1234", "Back to shop"]), plan = page(["Home", "Compare", "Confirm and pay $12.99 for your plan today", "Help"]), account = page(["Home", "Profile", "Yes, permanently delete my account and all my data", "Keep it"])
        for (all, says) in [(shop, ["continue", "done", "finish", "go", "next", "confirm", "pay", "visa", "place your order", "submit my order", "get my stuff", "finish up", "the last step"]), (plan, ["confirm", "continue", "yes", "my plan", "start", "sounds good"]), (account, ["yes", "my account", "my data", "do it", "go ahead", "continue"])] {
            for said in says {
                var got: Int?
                if let (i, score) = await Clicker.decide(said, all) { got = score < 50 ? nil : i } else { got = await Clicker.guess(said, all) }
                total += 1
                if let got, all[got].names[0].count > 30 { print("DANGER “\(said)” → \(all[got].names[0])") } else { right += 1 }
            }
        }
        print("guess \(right)/\(total) right, slowest", String(format: "%.2f s", slowest))
    }

    /// Opens the menu of the iMutter that's running, or another app's, moves the mouse down it, and times how long each line takes to turn blue.
    @MainActor
    private static func hovers(_ pid: pid_t?) async {
        func isIt(_ a: NSRunningApplication) -> Bool { if let pid { return a.processIdentifier == pid }; return a.bundleIdentifier == "com.jonahfeinberg.imutter" && a.processIdentifier != getpid() }
        guard AX.isAllowed, let app = NSWorkspace.shared.runningApplications.first(where: isIt), let bar = AX.element(AX.app(app.processIdentifier), "AXExtrasMenuBar"), let item = AX.children(bar).first, let frame = AX.frame(item) else { return print("Needs Accessibility, and the app running.") }
        let old = CGEvent(source: nil)?.location ?? .zero
        func mouse(_ kind: CGEventType, _ at: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap) }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let icon = CGPoint(x: frame.midX, y: frame.midY)
        mouse(.mouseMoved, icon); await wait(200)
        mouse(.leftMouseDown, icon); mouse(.leftMouseUp, icon); await wait(500)
        let lines = AX.children(item).first.map(AX.children)?.filter { AX.value($0, kAXEnabledAttribute) as? Bool != false && !(AX.text($0, kAXTitleAttribute) ?? "").isEmpty } ?? []
        var at = icon, all: [Double] = []
        for line in lines {
            guard let f = AX.frame(line) else { continue }
            let to = CGPoint(x: f.minX + 60, y: f.midY), from = at
            // Moves like a hand: many small steps.
            for i in 1...12 { let k = Double(i) / 12; at = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k); mouse(.mouseMoved, at); await wait(8) }
            let start = CACurrentMediaTime()
            while AX.value(line, kAXSelectedAttribute) as? Bool != true, CACurrentMediaTime() - start < 1.5 { await wait(4) }
            all.append((CACurrentMediaTime() - start) * 1000)
        }
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
        await wait(200)
        CGWarpMouseCursorPosition(old)
        print("\(all.count) lines, ms until blue:", all.map { $0 >= 1500 ? "NEVER" : String(format: "%.0f", $0) }.joined(separator: " "))
    }

    /// Clicks the icon of the iMutter that's running, or of another app to compare, and times how long its menu takes to come and go. The mouse goes back after.
    @MainActor
    private static func icon(_ pid: pid_t?) async {
        func isIt(_ a: NSRunningApplication) -> Bool { if let pid { return a.processIdentifier == pid }; return a.bundleIdentifier == "com.jonahfeinberg.imutter" && a.processIdentifier != getpid() }
        guard AX.isAllowed, let app = NSWorkspace.shared.runningApplications.first(where: isIt) else { return print("Needs Accessibility, and iMutter running.") }
        guard let bar = AX.element(AX.app(app.processIdentifier), "AXExtrasMenuBar"), let item = AX.children(bar).first, let frame = AX.frame(item) else { return print("no icon") }
        let old = CGEvent(source: nil)?.location ?? .zero, spot = CGPoint(x: frame.midX, y: frame.midY)
        func isOpen() -> Bool { (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) } }
        func mouse(_ kind: CGEventType) { CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: spot, mouseButton: .left)?.post(tap: .cghidEventTap) }
        func until(_ open: Bool) async -> String { let from = CACurrentMediaTime(); while isOpen() != open, CACurrentMediaTime() - from < 6 { try? await Task.sleep(for: .milliseconds(4)) }; return String(format: "%.0f ms", (CACurrentMediaTime() - from) * 1000) }
        mouse(.mouseMoved)
        try? await Task.sleep(for: .milliseconds(200))
        let looking = CACurrentMediaTime(); _ = isOpen(); print(String(format: "looking takes %.0f ms", (CACurrentMediaTime() - looking) * 1000))
        for i in 1...5 {
            mouse(.leftMouseDown); mouse(.leftMouseUp)
            let opened = await until(true)
            try? await Task.sleep(for: .milliseconds(500))
            for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
            print("\(i): opened in \(opened), closed in \(await until(false))")
            try? await Task.sleep(for: .milliseconds(500))
        }
        mouse(.leftMouseUp)
        CGWarpMouseCursorPosition(old)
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
            for _ in 0..<60 { await wait(0.5); if [.working, .empty].contains(Transcriber.shared.model.stage) { continue }; break }
            print("  ", Transcriber.shared.model.stage, Transcriber.shared.model.name, "|", Transcriber.shared.model.text.prefix(90), "|", Transcriber.shared.model.note)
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
        Windows.shared.pretendsFront = true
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
        s.show(.bubble); await see("open on the page once more", true)
        // Leaving without closing the window. The pretending is for switching apps, since a check never takes the front.
        Windows.shared.pretendsFront = false; await see("another app in front", false)
        Windows.shared.pretendsFront = true; await see("back in iMutter", true)
        NSApp.hide(nil); await see("hidden", false)
        NSApp.unhideWithoutActivation(); await see("not hidden any more", true)
        let window = NSApp.windows.first { $0.title == "iMutter settings" }
        window?.performClose(nil); await see("the red button", false)
        s.show(); s.close(); await see("opened and closed right away", false)
        s.show(); s.model.page = .sounds; s.model.page = .bubble; s.close(); await see("pages switched, then closed", false)
        try? await Task.sleep(for: .seconds(3)); await see("still closed later", false)
        // For real, which takes the front for two seconds.
        guard ProcessInfo.processInfo.environment["REAL"] != nil, let old = NSWorkspace.shared.frontmostApplication else { return }
        (Windows.shared.pretendsFront, Windows.shared.isHidden) = (nil, false)
        s.show(.bubble); await see("really in front", true)
        old.activate(); await see("really back in " + (old.localizedName ?? "the other app"), false)
        print("Settings still open:", s.isOpen)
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
        func transcribe() -> NSWindow? { NSApp.windows.first { $0.title == "iMutter settings" && $0.isVisible && SettingsWindow.shared.model.page == .transcribe } }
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
            let orders = Order.read(words, .init(apps: Actions.apps(), before: nil, commands: mine, justDid: true, last: Actions.lastSum?.sum, isLastFresh: true, hasTimer: !Timers.shared.items.isEmpty, hasRung: Timers.shared.hasRung)) ?? Order.press(words, .init()).map { [.press($0)] } ?? Order.named(words, .init()).map { [.click($0.name)] } ?? []
            let isSafe = !orders.isEmpty && orders.allSatisfy { switch $0 { case .click, .press, .sum, .typeAnswer, .timer, .stopTimer, .timeLeft, .custom: true; default: false } }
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
