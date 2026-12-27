import AppKit
import Observation

/// One round of talking, from pressing the keys to the finished text.
@MainActor @Observable
final class Dictation {
    static let shared = Dictation()
    enum State: Equatable { case idle, listening, thinking, error }
    struct Notice: Equatable { var text: String; var button: String?; var id = UUID() }

    private(set) var state = State.idle
    private(set) var notice: Notice?
    private(set) var isHandsFree = false
    var pausedUntil: Date?
    var level: Float { microphone.level }
    /// Set while the setup guide or a settings page wants the words instead of the app in front.
    @ObservationIgnored var catcher: ((String, Bool) -> Void)?

    @ObservationIgnored private let microphone = Microphone()
    @ObservationIgnored private(set) var field: TypingField?
    @ObservationIgnored private var previous: (field: TypingField, text: String, date: Date)?
    @ObservationIgnored private var listener: LiveListener?
    @ObservationIgnored private var composer: Composer?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var target: String?
    @ObservationIgnored private var isLiteral = false
    @ObservationIgnored private var steady = Steady()
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var noticeAction: (() -> Void)?
    @ObservationIgnored private var hideNotice: Task<Void, Never>?
    @ObservationIgnored var onShimmer: ([CGRect]) -> Void = { _ in }
    @ObservationIgnored private var clipboard: String?
    @ObservationIgnored private var startsAgain: Bool?
    @ObservationIgnored private var checkedEarlier = false
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var lastSeen: String?
    @ObservationIgnored private var isCaught = false

    private var choices: Choices { Settings.shared.choices }
    var isActive: Bool { state == .listening || state == .thinking }

    // MARK: Start and stop

    func start(literal: Bool = false) {
        guard state != .listening else { return }
        // Still finishing the last one. Start as soon as it's done.
        if state == .thinking { startsAgain = literal; return }
        if let pausedUntil, pausedUntil > Date() { return say("iMutter is paused.", button: "Resume") { self.pausedUntil = nil } }
        guard SpeechEngine.isDownloaded else { return fail("The speech model isn’t downloaded yet. Open Settings to get it.") }
        guard MicrophoneAccess.isAllowed else { return fail("iMutter needs the microphone.") { SetupWindow.shared.show(onlyMissing: true) } }
        round += 1
        let mine = round, c = choices
        loop?.cancel()
        notice = nil
        isLiteral = literal || c.literal
        isHandsFree = false
        steady = Steady()
        target = nil
        clipboard = NSPasteboard.general.string(forType: .string)
        checkedEarlier = false
        isCaught = catcher != nil && NSApp.isActive
        if !isCaught {
            guard let new = TypingField() else { return fail("There’s nowhere to type.") }
            if c.skipsPasswords, new.isPassword { return fail("iMutter doesn’t type in password fields.") }
            finishWatching()
            field = new
        } else { field = nil }
        var rules = CleanRules(fillers: c.fillers, fixesCorrections: c.fixesCorrections, voiceEdits: c.voiceEdits, lists: c.lists, emoji: c.emoji, math: c.math, dates: c.dates)
        rules.code = c.code == .always || (c.code == .codeApps && field?.place.isCode == true)
        let composer = Composer(rules: rules, names: c.words.map(\.word))
        self.composer = composer
        composer.onChange = { [weak self] in self?.showLive() }
        let check: (@Sendable ([Float]) async -> Bool)? = c.onlyMyVoice ? { @Sendable in await Voice.shared.isMe($0) } : nil
        let listener = LiveListener(boost: c.whisper, chime: Chime.leak(), keepsVoice: check)
        self.listener = listener
        state = .listening
        if c.pausesMusic { Music.pause() }
        Chime.play(.start)
        Task { try? await LanguageModel.shared.load() }
        loop = Task { [microphone] in
            do { try await microphone.start(device: c.microphone) } catch { if self.round == mine { self.fail("The microphone didn’t start.") }; return }
            while !Task.isCancelled, self.round == mine, self.state == .listening {
                await listener.add(microphone.take())
                if let heard = try? await listener.read(), !Task.isCancelled, self.round == mine, self.state == .listening {
                    let words = Rules.heard(self.steady.take(heard), c, self.field?.place ?? Place(), literal: self.isLiteral)
                    self.reachEarlier(words)
                    if !self.isLiteral { composer.hear(words, quiet: heard.quiet) } else { composer.hearOnly(words) }
                    self.showLive()
                }
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
    }

    func goHandsFree() { if state == .listening { isHandsFree = true } }

    /// The keys were tapped once. Unless a second tap follows, this wasn't meant.
    func tapped() {
        let mine = round
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            if round == mine, state == .listening, !isHandsFree { cancel() }
        }
    }

    func disturb() { if isActive { field?.disturb() } else { previous?.field.disturb() } }

    /// "Change Tuesday to Thursday" right after a dictation is about that dictation.
    private func reachEarlier(_ words: String) {
        guard !checkedEarlier, !words.isEmpty else { return }
        checkedEarlier = true
        guard !isLiteral, choices.voiceEdits, Composer.changesEarlier(words), let previous, let field, Date().timeIntervalSince(previous.date) < 120, field.resume(previous.field) else { return }
        composer?.earlier = previous.text
    }

    /// Escape: take back what was typed. True if there was something to cancel.
    func cancel(quietly: Bool = false) {
        guard isActive else { return }
        round += 1
        loop?.cancel()
        composer?.cancel()
        target = nil
        let field = field, before = composer?.earlier ?? ""
        Task { [microphone] in microphone.stop(); await writer?.value; await field?.write(before) }
        if isCaught { catcher?("", true) }
        end(quietly: quietly)
    }

    func stop() {
        startsAgain = nil
        guard state == .listening, let listener, let composer else { return }
        let mine = round, c = choices, literal = isLiteral
        state = .thinking
        loop?.cancel()
        Task { [microphone] in
            // The last syllable is still on its way from the hardware.
            try? await Task.sleep(for: .milliseconds(120))
            await listener.add(microphone.take())
            microphone.stop()
            Music.resume()
            await loop?.value
            guard let heard = try? await listener.finish(), round == mine else { if round == mine { fail("iMutter couldn’t read that.") }; return }
            var words = Rules.heard(heard.text, c, field?.place ?? Place(), literal: literal)
            guard !words.isEmpty else { target = nil; await writer?.value; await field?.write(composer.earlier); end(); return }
            reachEarlier(words)
            var sends = false
            if c.sendIt, !literal, c.sendItEverywhere || c.sendItApps.contains(field?.place.bundle ?? ""), let hit = words.range(of: #"[\s,.]*\bsend it\W*$"#, options: [.regularExpression, .caseInsensitive]) {
                sends = true
                words = String(words[..<hit.lowerBound])
                if let last = words.last, last.isLetter || last.isNumber { words += "." }
            }
            let seconds = await listener.seconds
            if let field, !field.selection.isEmpty, field.selection.count < 4000, !literal {
                await replaceSelection(field, words, seconds, mine)
                return
            }
            var text = literal ? composer.plain(words) : await composer.finish(words, finalCheck: c.finalCheck)
            guard round == mine else { return }
            let place = field?.place ?? Place()
            let made = Rules.finish(text, choices: c, place: place, clipboard: clipboard, literal: literal)
            text = await Plugin.apply(made.text, on: c.pluginsOn)
            await deliver(text, raw: words, made: made, seconds: seconds, sends: sends, mine: mine)
        }
    }

    private func deliver(_ text: String, raw: String, made: Rules.Result, seconds: Double, sends: Bool, mine: Int) async {
        target = nil
        await writer?.value
        guard round == mine else { return }
        let app = field?.place.appName ?? "iMutter", earlier = composer?.earlier ?? ""
        let said = earlier.isEmpty || !text.hasPrefix(earlier) ? text : String(text.dropFirst(earlier.count))
        let item = Dictated(app: app, raw: raw, text: said.trimmingCharacters(in: .whitespaces), seconds: seconds)
        let changed = Cleaner.reachesBack(raw) && Phrase.words(said).count < Phrase.words(raw).count
        defer { History.shared.add(item, corrections: changed ? 1 : 0); try? FileManager.default.removeItem(at: Paths.unfinished) }
        if isCaught { catcher?(text, true); end(); return }
        guard let field else { end(); return }
        let old = field.typed
        guard field.returnIfPossible(), await field.write(text) else {
            History.copy(said.trimmingCharacters(in: .whitespaces))
            end()
            say("You moved, so iMutter stopped typing. The full text is copied.")
            return
        }
        shimmer(old, text, field)
        if made.wantedBold, field.place.format != .markdown {
            let worked = made.bold.isEmpty ? false : await field.bold(made.bold)
            if !worked { say("This app can’t do bold here.") }
        }
        if let blank = made.blank { field.select(blank) }
        previous = (field, text, Date())
        watchForFixes()
        if sends { try? await Task.sleep(for: .milliseconds(60)); if field.isInFront { field.pressReturn() }; previous = nil }
        let kept = Rules.finish(composer?.plain(raw) ?? raw, choices: choices, place: field.place).text
        end()
        if composer?.appliedEdit == true, notice == nil, kept != text, !sends {
            say("Edited what you said.", button: "Keep my words") { Task { if field.returnIfPossible(), await field.write(kept) { self.previous = (field, kept, Date()) } else { History.copy(kept); self.say("Copied your words instead.") } } }
        }
    }

    private func replaceSelection(_ field: TypingField, _ words: String, _ seconds: Double, _ mine: Int) async {
        let selected = field.selection
        var out = Phrase.words(selected).count <= 3 && Phrase.words(words).count <= 3 && !Phrase.matches(#"\b(make|delete|remove|bold|caps|uppercase|lowercase|capital|fix|shorter|longer|emoji|translate|turn|list)\b"#, words) ? words : (try? await Cleaner.edit(selection: selected, spoken: words))
        guard round == mine else { return }
        if var new = out {
            // A replacement inside a sentence matches the capitals and ending of what it replaces.
            if let last = new.last, ".".contains(last), selected.last != last, Phrase.words(new).count <= 6 { new.removeLast() }
            if selected.first?.isLowercase == true, let first = new.first, first.isUppercase, !Rules.isProper(String(new.prefix { $0.isLetter })), Phrase.words(new).count <= 6 { new = first.lowercased() + new.dropFirst() }
            var place = field.place
            place.before = nil
            place.after = nil
            out = Rules.finish(new, choices: Choices(from: choices, keepingStyle: false), place: place, clipboard: clipboard).text
        }
        guard let out, field.returnIfPossible(), await field.replaceSelection(with: out) else { if let out { History.copy(out) }; fail("Couldn’t change the selected text. The new version is copied."); return }
        History.shared.add(Dictated(app: field.place.appName, raw: words, text: out, seconds: seconds), corrections: 0)
        previous = (field, out, Date())
        end()
        say("Changed the selected text.", button: "Undo") { Task { if field.returnIfPossible() { await field.write(selected) } } }
    }

    private func end(quietly: Bool = false) {
        state = .idle
        isHandsFree = false
        microphone.stop()
        Music.resume()
        // Starting again right away has its own sound, and this one would be heard by the microphone.
        if !quietly, startsAgain == nil { Chime.play(.stop) }
        if let literal = startsAgain { startsAgain = nil; start(literal: literal) } else { HotkeyCenter.shared.reset() }
    }

    // MARK: Live typing

    private func showLive() {
        guard state == .listening, let composer else { return }
        try? composer.plain.write(to: Paths.unfinished, atomically: true, encoding: .utf8)
        let raw = isLiteral ? composer.plain : composer.text
        let text = Rules.finish(raw, choices: choices, place: field?.place ?? Place(), clipboard: clipboard, isFinal: false, literal: isLiteral).text
        if isCaught { catcher?(text, false); return }
        guard let field, field.selection.isEmpty, !choices.thinkOutLoud || isLiteral else { return }
        target = text
        guard writer == nil else { return }
        writer = Task {
            while let next = target, !Task.isCancelled {
                target = nil
                let old = field.typed
                guard await field.write(next) else { break }
                shimmer(old, next, field)
            }
            writer = nil
        }
    }

    /// Glints over words that were changed after being typed.
    private func shimmer(_ old: String, _ new: String, _ field: TypingField) {
        guard choices.shimmer, !old.isEmpty, !new.hasPrefix(old) else { return }
        let head = zip(old, new).prefix { $0 == $1 }.count, tail = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        let start = String(new.prefix(head)), middle = String(new.dropFirst(head).dropLast(min(tail, new.count - head)))
        guard middle.count > 1, middle.count < 160, let rect = field.bounds(of: NSRange(location: (start as NSString).length, length: (middle as NSString).length)) else { return }
        onShimmer([rect])
    }

    // MARK: Messages

    func say(_ text: String, button: String? = nil, action: (() -> Void)? = nil) {
        let new = Notice(text: text, button: button)
        notice = new
        noticeAction = action
        hideNotice?.cancel()
        hideNotice = Task { try? await Task.sleep(for: .seconds(button == nil ? 3.5 : 6)); if !Task.isCancelled, notice?.id == new.id { notice = nil; if state == .error { state = .idle } } }
    }

    func fail(_ text: String, action: (() -> Void)? = nil) {
        round += 1
        loop?.cancel()
        microphone.stop()
        Music.resume()
        HotkeyCenter.shared.reset()
        state = .error
        Chime.play(.error)
        say(text, button: action == nil ? nil : "Fix", action: action)
    }

    func pressNotice() { let action = noticeAction; notice = nil; if state == .error { state = .idle }; action?() }

    // MARK: Learning

    /// Keeps an eye on what was just typed for a minute. A sent message is gone from its box, so the last version seen is what counts.
    private func watchForFixes() {
        watching?.cancel()
        lastSeen = nil
        guard choices.learnsFromFixes || choices.learnsStyle, let field = previous?.field else { return }
        watching = Task {
            for _ in 0..<85 {
                try? await Task.sleep(for: .milliseconds(700))
                if Task.isCancelled { return }
                guard let now = field.currentText(), !now.isEmpty else { break }
                lastSeen = now
            }
            if !Task.isCancelled { finishWatching() }
        }
    }

    private func finishWatching() {
        watching?.cancel()
        watching = nil
        let now = previous?.field.currentText().flatMap { $0.isEmpty ? nil : $0 } ?? lastSeen
        lastSeen = nil
        guard let now, let previous, now != previous.text else { return }
        learn(from: previous.text, to: now, in: previous.field.place)
    }

    /// Remembers a name the person fixed by hand, or the way they like things written.
    func learn(from old: String, to now: String, in place: Place) {
        if choices.learnsStyle, let name = Rules.styleFor(place, choices)?.name, let i = choices.styles.firstIndex(where: { $0.name == name }) {
            let before = choices.styles[i]
            var new = before
            let learned = new.learn(from: old.trimmingCharacters(in: .whitespacesAndNewlines), to: now.trimmingCharacters(in: .whitespacesAndNewlines))
            if !learned.isEmpty {
                Settings.shared.choices.styles[i] = new
                self.previous?.text = now
                say("Learned: \(learned.joined(separator: ", ")).", button: "Undo") { if let i = Settings.shared.choices.styles.firstIndex(where: { $0.id == before.id }) { Settings.shared.choices.styles[i] = before } }
                return
            }
        }
        guard choices.learnsFromFixes else { return }
        for (heard, word) in Self.fixes(from: old, to: now) {
            var c = choices
            if let i = c.words.firstIndex(where: { $0.word == word }) {
                guard !c.words[i].heardAs.contains(heard) else { continue }
                c.words[i].heardAs.append(heard)
            } else { c.words.append(KnownWord(word: word, heardAs: [heard], learned: true)) }
            Settings.shared.choices = c
            say("Learned “\(word)”.", button: "Undo") { Settings.shared.choices.words.removeAll { $0.word == word && $0.learned } }
        }
    }

    /// Single words that were swapped for a similar-sounding name.
    static func fixes(from old: String, to new: String) -> [(String, String)] {
        let a = Phrase.words(old).map(String.init), b = Phrase.words(new).map(String.init)
        guard a.count > 1, abs(a.count - b.count) <= 6 else { return [] }
        let trim = CharacterSet.punctuationCharacters
        return zip(a, b).compactMap { x, y in
            let x = x.trimmingCharacters(in: trim), y = y.trimmingCharacters(in: trim)
            guard x != y, x.count > 2, y.count > 2, y.first!.isUppercase, Phrase.bare(x) != Phrase.bare(y), Rules.isProper(y), Phrase.distance(x.lowercased(), y.lowercased()) <= max(2, y.count / 2) || Phrase.distance(Rules.sound(x), Rules.sound(y)) <= 1 else { return nil }
            // Only a word that isn't one at all gets replaced from now on. "Tuesday" to "Thursday" is just a change of plan.
            return Rules.isUnknown(x) ? (x, y) : nil
        }
    }
}

extension Choices {
    init(from other: Choices, keepingStyle: Bool) {
        self = other
        if !keepingStyle { styleForApp = [:]; otherStyle = "" }
    }
}
