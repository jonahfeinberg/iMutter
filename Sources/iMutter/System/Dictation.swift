import AppKit
import Observation

/// One round of talking, from pressing the keys to the finished text.
@MainActor @Observable
final class Dictation {
    static let shared = Dictation()
    enum State: Equatable { case idle, listening, thinking, error }
    struct Notice: Equatable { var title = ""; var text: String; var button: String?; var id = UUID() }

    private(set) var state = State.idle
    private(set) var notice: Notice?
    private(set) var isHandsFree = false
    /// Words to show under the bubble while talking, and what they're for.
    private(set) var caption = ""
    private(set) var heading = ""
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
    /// How long it's been quiet, and the words that were typed in the last break.
    @ObservationIgnored private var quiet = 0.0
    @ObservationIgnored private var printedFrom = ""
    @ObservationIgnored private var around = Order.Around()
    @ObservationIgnored private var printing: Task<Void, Never>?
    /// What was just done instead of typed, in case it wasn't meant.
    private struct Did { var words: String, field: TypingField, back: Actions.Back, date = Date() }
    /// When the words last stopped changing.
    @ObservationIgnored private var still: (words: String, date: Date)?
    @ObservationIgnored private var did: Did?
    private var recent: Did? { did.flatMap { Date().timeIntervalSince($0.date) < 30 ? $0 : nil } }
    @ObservationIgnored private var obeyedFrom = ""
    /// Doing something while the keys are still held, and whether they were let go meanwhile.
    @ObservationIgnored private var isObeying = false
    @ObservationIgnored private var letGo = false
    @ObservationIgnored private var isLiteral = false
    @ObservationIgnored private var steady = Steady()
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var noticeAction: (() -> Void)?
    @ObservationIgnored private var hideNotice: Task<Void, Never>?
    @ObservationIgnored var onShimmer: ([CGRect]) -> Void = { _ in }
    @ObservationIgnored private var clipboard: String?
    /// Someone who starts talking again before the last words are done. Their sound is kept until it's their turn.
    private struct Next { var isLiteral: Bool, isHandsFree = false, endsOnQuiet = false, isOver = false, isClosed = false, sound: [Float] = [] }
    @ObservationIgnored private var next: Next?
    /// The keys were only tapped, but there was talking. Then it's over when the talking is.
    @ObservationIgnored private var endsOnQuiet = false
    @ObservationIgnored private var microphoneIsOn = false
    @ObservationIgnored private var checkedEarlier = false
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var lastSeen: String?
    @ObservationIgnored private var isCaught = false

    private var choices: Choices { Settings.shared.choices }
    var isActive: Bool { state == .listening || state == .thinking }

    // MARK: Start and stop

    /// Listens from the moment the key goes down, before it's sure that it's for talking.
    func getReady() {
        guard !microphoneIsOn, MicrophoneAccess.isAllowed, SpeechEngine.isDownloaded else { return }
        microphone.warm(device: choices.microphone)
    }
    func neverMind() { microphone.cool() }

    func start(literal: Bool = false) {
        // Holding the keys after a tap takes over from it.
        guard state != .listening else { endsOnQuiet = false; return }
        // Still finishing the last one. The microphone is on already, so nothing said in the meantime gets lost.
        if state == .thinking {
            if next == nil { next = Next(isLiteral: literal) } else { next?.isOver = false; next?.isClosed = false; next?.endsOnQuiet = false }
            if !microphoneIsOn { microphoneIsOn = true; Task.detached(priority: .userInitiated) { [microphone, choices] in try? await microphone.start(device: choices.microphone) } }
            Hush.begin()
            return
        }
        guard SpeechEngine.isDownloaded else { return fail("The speech model isn’t downloaded yet. Open Settings to get it.") }
        guard MicrophoneAccess.isAllowed || Microphone.feed != nil else { return fail("iMutter needs the microphone.") { SetupWindow.shared.show(onlyMissing: true) } }
        notice = nil
        Timers.shared.silence()
        isLiteral = literal || choices.literal
        isHandsFree = false
        isObeying = false
        endsOnQuiet = false
        listen()
    }

    /// What was said while the last words were still being finished.
    private func begin(_ next: Next) {
        isLiteral = next.isLiteral || choices.literal
        isHandsFree = next.isHandsFree
        isObeying = false
        endsOnQuiet = next.endsOnQuiet
        listen(early: next.sound, isClosed: next.isClosed)
        if next.isOver, state == .listening { stop() }
    }

    private func closeMicrophone() { microphoneIsOn = false; microphone.stop() }

    /// `again` is for going on after an order, with the keys still held. `early` is sound from before it was this one's turn.
    private func listen(again: Bool = false, early: [Float]? = nil, isClosed: Bool = false) {
        round += 1
        let mine = round, c = choices
        // Before anything else, since people start talking right away. It can still be on from before.
        let opening: Task<Void, Error>? = isClosed || microphoneIsOn ? nil : Task.detached(priority: .userInitiated) { [microphone] in try await microphone.start(device: c.microphone) }
        if opening != nil { microphoneIsOn = true }
        loop?.cancel()
        steady = Steady()
        obeyedFrom = ""
        still = nil
        target = nil
        quiet = 0
        printedFrom = ""
        printing?.cancel()
        printing = nil
        (caption, heading) = ("", "")
        clipboard = NSPasteboard.general.string(forType: .string)
        checkedEarlier = false
        isCaught = catcher != nil && NSApp.isActive
        if !isCaught {
            guard let new = TypingField() else { return again ? end() : fail("There’s nowhere to type.") }
            if c.skipsPasswords, new.isPassword { return again ? end() : fail("iMutter doesn’t type in password fields.") }
            finishWatching()
            settle(in: new)
        } else { field = nil }
        let rules = CleanRules(fillers: c.fillers, fixesCorrections: c.fixesCorrections, voiceEdits: c.voiceEdits)
        let composer = Composer(rules: rules)
        composer.matcher = c.words.isEmpty ? nil : SoundMatcher(c.words.map(\.word))
        self.composer = composer
        composer.onChange = { [weak self] in self?.showLive() }
        let check: (@Sendable ([Float]) async -> Bool)? = c.onlyMyVoice ? { @Sendable in await Voice.shared.isMe($0) } : nil
        let listener = LiveListener(chime: again || early != nil ? nil : Chime.leak(), early: early ?? [], keepsVoice: check)
        self.listener = listener
        state = .listening
        if !again {
            if c.pausesMusic { Music.pause() }
            if early == nil { Chime.play(.start) }
        }
        // The start sound has to finish first.
        Hush.begin(after: again || early != nil ? 0 : Chime.length(.start))
        let edits = field?.selection.isEmpty == false
        if !isLiteral { Task { if edits { await Editor.warmUp() } else { await Cleaner.warmUp(rules) } } }
        if c.usesNearbyText { lookAround(composer, mine) }
        loop = Task { [microphone] in
            // It can still be on from before.
            do { try await opening?.value } catch { if self.round == mine { self.fail("The microphone didn’t start.") }; return }
            var isNew = again
            while !Task.isCancelled, self.round == mine, self.state == .listening {
                await listener.add(microphone.take())
                if let heard = try? await listener.read(), !Task.isCancelled, self.round == mine, self.state == .listening {
                    let words = self.sorted(Rules.heard(self.steady.take(heard), c, self.field?.place ?? Place(), literal: self.isLiteral))
                    // The app that just opened may have needed a moment to put the cursor somewhere.
                    if isNew, !words.isEmpty, !self.isCaught { isNew = false; if let new = TypingField(), !(c.skipsPasswords && new.isPassword) { self.settle(in: new); if c.usesNearbyText { self.lookAround(composer, mine) } } }
                    self.reachEarlier(words)
                    if !self.isLiteral, self.heading.isEmpty { composer.hear(words, quiet: heard.quiet) } else { composer.hearOnly(words) }
                    self.quiet = heard.quiet
                    self.showLive()
                    if self.endsOnQuiet, heard.quiet >= 0.6, !heard.text.isEmpty { self.stop(); return }
                    if heard.quiet >= 0.8 {
                        if let wish = await self.wishSoFar(words, listener, mine) { self.obey(wish, words, await listener.seconds); return }
                        self.printSoFar(mine)
                    }
                }
                // Only a tap after all.
                if self.endsOnQuiet, self.round == mine, self.state == .listening, await listener.seconds > 1.1, await listener.text.isEmpty { self.cancel(quietly: true); return }
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
    }

    private func settle(in new: TypingField) {
        field = new
        heading = !new.selection.isEmpty && new.selection.count < 4000 && !isLiteral ? "Change the selected text" : ""
        around = Order.Around()
        Brands.add(apps: Actions.apps().map(\.name))
        guard choices.doesOrders, !isLiteral else { return }
        let sum = Actions.lastSum
        around = Order.Around(apps: Actions.apps(), before: new.element == nil ? nil : new.place.before, isBrowser: Actions.isBrowser(new.place.bundle), hasSelection: !new.selection.isEmpty,
                              hasDraft: previous.map { $0.field.pid == new.pid && Date().timeIntervalSince($0.date) < 120 } ?? false,
                              commands: choices.commands, justDid: recent != nil, isChat: Rules.styleFor(new.place, choices)?.name == "Texting",
                              last: sum.flatMap { Date().timeIntervalSince($0.date) < 1800 ? $0.sum : nil }, isLastFresh: sum.map { Date().timeIntervalSince($0.date) < 120 } ?? false,
                              hasTimer: !Timers.shared.items.isEmpty, hasRung: Timers.shared.hasRung, hasMusic: Music.isAround, isTranscribing: Transcriber.shared.isWorking)
    }

    /// Reads what's on screen while the person talks, so it never makes them wait.
    private func lookAround(_ composer: Composer, _ mine: Int) {
        guard let field else { return }
        Task {
            let screen = await Screen.read(field.element, pid: field.pid)
            guard round == mine else { return }
            field.place.site = screen.site
            field.place.box = screen.box
            composer.matcher = SoundMatcher(choices.words.map(\.word) + Screen.terms(in: screen.text) + screen.owners(app: field.place.appName))
        }
    }

    private func sorted(_ words: String) -> String { composer?.matcher?.fixed(words) ?? words }

    func goHandsFree() {
        if next != nil { next?.isHandsFree = true; next?.endsOnQuiet = false; return }
        if state == .listening { isHandsFree = true; endsOnQuiet = false }
    }

    /// The keys were tapped once. Without a second tap, this goes on only if someone is talking, until they stop.
    func tapped() {
        let mine = round, waits = next != nil
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            if next != nil { if next?.isHandsFree == false { next?.endsOnQuiet = true } } else if round == mine || waits, state == .listening, !isHandsFree { endsOnQuiet = true }
        }
    }

    /// The talk key turned out to be part of another shortcut. Only what it started goes away, never the words from before.
    func abort() {
        if next != nil { next = nil; if state == .thinking, !isObeying { closeMicrophone(); Hush.end() }; return }
        if state == .listening { cancel(quietly: true) }
    }

    func disturb() { if isActive { field?.disturb() } else { previous?.field.disturb() } }

    /// "Change Tuesday to Thursday" right after a dictation is about that dictation.
    private func reachEarlier(_ words: String) {
        guard !checkedEarlier, !words.isEmpty else { return }
        checkedEarlier = true
        guard !isLiteral, choices.voiceEdits, Composer.changesEarlier(words), let previous, let field, Date().timeIntervalSince(previous.date) < 120, field.resume(previous.field) else { return }
        composer?.earlier = previous.text
    }

    /// Escape: take back what was typed. The words can still be brought back for a moment, and stay in Recent.
    func cancel(quietly: Bool = false) {
        guard isActive else { return }
        next = nil
        let words = composer.map { Rules.finish($0.plain, choices: choices, place: self.field?.place ?? Place(), clipboard: clipboard, literal: isLiteral).text } ?? "", isLost = !isCaught && !isObeying && !Phrase.bare(words).isEmpty
        round += 1
        loop?.cancel()
        composer?.cancel()
        target = nil
        let field = field, before = composer?.earlier ?? ""
        Task { await writer?.value; await field?.write(before) }
        if isCaught { catcher?("", true) }
        if isLost { History.shared.keep(words, app: field?.place.appName ?? "") }
        try? FileManager.default.removeItem(at: Paths.unfinished)
        end(quietly: quietly)
        if isLost, !quietly, let field { say("Canceled.", button: "Bring it back", lasts: 8) { self.putBack(words, field) } }
    }

    /// Types words that were taken away, or copies them if their place is gone.
    private func putBack(_ words: String, _ field: TypingField) {
        Task {
            await writer?.value
            if field.returnIfPossible(), await field.write(words) { previous = (field, words, Date()) } else { History.copy(words); say("The words are copied.") }
        }
    }

    func stop() {
        if state == .thinking, next != nil {
            next?.isOver = true
            Task {
                // The last syllable is still on its way from the hardware.
                try? await Task.sleep(for: .milliseconds(120))
                guard state == .thinking, next?.isOver == true, next?.isClosed == false else { return }
                next?.sound += microphone.take()
                next?.isClosed = true
                if !isObeying { closeMicrophone() }
            }
            return
        }
        if isObeying { letGo = true }
        guard state == .listening, let listener, let composer else { return }
        let mine = round, c = choices, literal = isLiteral
        state = .thinking
        loop?.cancel()
        if !literal { composer.prepare() }
        Task { [microphone] in
            // The last syllable is still on its way from the hardware.
            try? await Task.sleep(for: .milliseconds(120))
            await listener.add(microphone.take())
            // Unless someone is already talking again.
            if next == nil { closeMicrophone(); Hush.end(); Music.resume() }
            await loop?.value
            guard let heard = try? await listener.finish(), round == mine else { if round == mine { fail("iMutter couldn’t read that.") }; return }
            var words = sorted(Rules.heard(heard.text, c, field?.place ?? Place(), literal: literal))
            // Words that were already understood don't vanish because the last read missed them.
            if words.isEmpty, !Phrase.matches(LiveListener.hums, composer.heard) { words = composer.heard }
            guard !words.isEmpty else {
                target = nil
                await writer?.value
                await field?.write(composer.earlier)
                let spoke = await listener.hadVoice
                end()
                if spoke, state == .idle, !isCaught { say("iMutter heard you, but couldn’t make out any words.") }
                return
            }
            if !literal, let field, let wish = await wish(in: words) {
                guard round == mine else { return }
                await follow(wish, words, field)
                if round == mine { end() }
                return
            }
            guard round == mine else { return }
            reachEarlier(words)
            var sends = false
            if !literal, mayEnter {
                if let kept = Spoken.beforeEnter(words, sendIt: c.sendIt, pressEnter: c.pressesEnter) {
                    sends = true
                    words = kept
                } else if let maybe = Spoken.maybeEnter(words, sendIt: c.sendIt, pressEnter: c.pressesEnter), await Order.endsWithSending(words, composer.rules) {
                    sends = true
                    words = maybe.before
                }
                guard round == mine else { return }
            }
            let seconds = await listener.seconds
            if let field, !field.selection.isEmpty, field.selection.count < 4000, !literal {
                await replaceSelection(field, words, seconds, mine)
                return
            }
            let spot = field?.place ?? Place()
            shape(composer, spot, c)
            var text = literal ? composer.plain(words) : await composer.finish(words)
            guard round == mine else { return }
            let place = field?.place ?? Place()
            let made = Rules.finish(text, choices: c, place: place, clipboard: clipboard, literal: literal)
            text = await Plugin.apply(made.text, on: c.pluginsOn)
            await deliver(text, raw: words, made: made, seconds: seconds, sends: sends, mine: mine)
        }
    }

    private var mayEnter: Bool { choices.sendItEverywhere || choices.sendItApps.contains(field?.place.bundle ?? "") }

    // MARK: Orders

    private enum Wish { case orders([Order]), regret(Order.Regret) }

    /// What to do, if what was said is something to do. Nil for words to type.
    private func wish(in words: String) async -> Wish? {
        let c = choices
        if recent != nil, let regret = Order.regrets(words) { return .regret(regret) }
        var found = c.doesOrders || c.sendIt || c.pressesEnter ? Order.read(words, around) : nil
        // "Click the link" can be part of a message, so there has to be one to click.
        if c.doesOrders, case .click(let name)? = found?.first, found?.count == 1, around.before != nil, TypingField.pretend == nil, await Clicker.find(name)?.isUnsure != false {
            // In an empty box, the model may still know which one it is.
            guard !around.isChat, around.before?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true, await Clicker.guess(name) != nil else { return nil }
        }
        // "Start the timer", if there's a button on the screen that does it.
        if found == nil, c.doesOrders, TypingField.pretend == nil, let press = Order.press(words, around, isSmallBox: field.map { $0.place.box != .text } ?? false), await Clicker.find(press) != nil { return .orders([.press(press)]) }
        // "Press liked videos", if that's on the screen. While something's being written, it has to be a clear match.
        if found == nil, c.doesOrders, TypingField.pretend == nil, let (name, isPress) = Order.named(words, around) {
            let isWriting = around.isChat || around.before?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false && field?.place.box == .text
            if isPress || !isWriting, let target = await Clicker.find(name), !target.isUnsure, target.score >= (isWriting ? 80 : isPress ? 58 : around.before == nil ? 66 : 80) { return .orders([.click(name)]) }
            // With nowhere to type, it can't be anything else. And in an empty box, only if the model finds it.
            if isPress, !isWriting { if around.before == nil { return .orders([.click(name)]) }; if await Clicker.guess(name) != nil { return .orders([.click(name)]) } }
        }
        // "Like this video". Only what's harmless, because nobody said to press anything.
        if found == nil, c.doesOrders, TypingField.pretend == nil, !Order.isUnclear(words, around), let (name, isAction) = Order.wanted(words, around), !Clicker.isSerious(name) {
            if let target = await Clicker.find(name), !target.isUnsure, target.score >= 80 { return .orders([.click(name)]) }
            if isAction, await Clicker.guess(name, strictly: true) != nil { return .orders([.click(name)]) }
        }
        if found == nil, c.doesOrders, let composer, Order.isUnclear(words, around) { found = await Order.ask(words, around, composer.rules) }
        guard let found else { return nil }
        if found == [.move(.enter)] {
            let isSend = !Phrase.matches(#"\b(enter|return)\b"#, words)
            return mayEnter && (isSend ? c.sendIt : c.pressesEnter) ? .orders(found) : nil
        }
        return c.doesOrders ? .orders(found) : nil
    }

    /// The same, for when the speaker stops but still holds the keys.
    private func wishSoFar(_ words: String, _ listener: LiveListener, _ mine: Int) async -> Wish? {
        guard !isLiteral, !isCaught, field != nil, !words.isEmpty, words != obeyedFrom else { return nil }
        obeyedFrom = words
        guard let found = await wish(in: words) else { return nil }
        if case .orders(let orders) = found {
            // A sent message can't be taken back, so that waits until the keys are let go.
            if orders == [.move(.enter)] || (Order.read(words, around) == nil && Order.isCutOff(words)) { return nil }
            // "Remind me to call Mom" may go on with "at 5".
            if still?.words != words { still = (words, Date()) }
            if let still, 0.8 + Date().timeIntervalSince(still.date) < Order.patience(orders) { obeyedFrom = ""; return nil }
        }
        // Still quiet, after thinking about it?
        await listener.add(microphone.take())
        // Nothing at all to read is as quiet as it gets.
        guard let now = try? await listener.read() as Heard??, now?.quiet ?? 1 >= 0.8, round == mine, state == .listening, !Task.isCancelled else { obeyedFrom = ""; return nil }
        return found
    }

    /// Does it right away, then keeps listening until the keys are let go.
    private func obey(_ wish: Wish, _ words: String, _ seconds: Double) {
        guard let field else { return }
        round += 1
        let mine = round
        (isObeying, letGo) = (true, false)
        printing?.cancel()
        composer?.cancel()
        state = .thinking
        Task {
            await follow(wish, words, field)
            guard round == mine else { return }
            isObeying = false
            if letGo || next != nil { end() } else { listen(again: true) }
        }
    }

    private func follow(_ wish: Wish, _ words: String, _ field: TypingField) async {
        target = nil
        await writer?.value
        // Words that were typed along the way weren't meant to be there. If they were after all, they're in Recent.
        if case .orders(let orders) = wish, orders != [.move(.enter)], Phrase.words(words).count >= 6 { History.shared.keep(words, app: field.place.appName) }
        if !field.typed.isEmpty { await field.write("") }
        try? FileManager.default.removeItem(at: Paths.unfinished)
        switch wish {
        case .regret(let regret): await takeBack(types: regret == .type)
        case .orders(let orders):
            guard field.isAppInFront else { return }
            // Changing the sound, or hearing it, needs it to be on.
            if orders.contains(where: { switch $0 { case .media, .volume, .custom: true; default: false } }) { Hush.end() }
            let (result, back) = await Actions.run(orders, field)
            previous = nil
            did = Did(words: words, field: field, back: back)
            let instead = { [self] in typeInstead() }
            switch result {
            case .answer(let what, let title): say(what, title: title, button: "Type it instead", lasts: 12, action: instead)
            case .done(let what): if orders != [.move(.enter)] { say(what, button: "Type it instead", action: instead) }
            case .failed(let why): say(why, button: "Type it instead", action: instead)
            }
        }
    }

    /// The button, which can be clicked while the keys are still held.
    private func typeInstead() {
        let wasListening = state == .listening
        guard !isObeying, state != .thinking else { return }
        if wasListening {
            round += 1
            loop?.cancel()
            composer?.cancel()
            (isObeying, letGo) = (true, false)
            state = .thinking
        }
        let mine = round
        Task {
            await takeBack(types: true)
            guard wasListening, round == mine else { return }
            isObeying = false
            if letGo || next != nil { end() } else { listen(again: true) }
        }
    }

    /// Puts things back how they were, and types the words if that's what they were for.
    private func takeBack(types: Bool) async {
        guard let last = did else { return }
        did = nil
        notice = nil
        let worked = await last.back()
        await Actions.bring(NSRunningApplication(processIdentifier: last.field.pid))
        guard types else { return say(worked ? "Took it back." : "That can’t be undone.") }
        // Back to where the words belonged, if that's still there.
        for _ in 0..<30 { if last.field.isInFront { break }; try? await Task.sleep(for: .milliseconds(50)) }
        let text = Rules.finish(last.words, choices: choices, place: last.field.place).text
        if last.field.isInFront, last.field.element != nil || TypingField.pretend != nil, await last.field.write(text) {
            previous = (last.field, text, Date())
            if !worked { say("Typed it, but the rest can’t be undone.") }
        } else { History.copy(text); say("The words are copied.") }
    }

    private func deliver(_ made: String, raw: String, made result: Rules.Result, seconds: Double, sends: Bool, mine: Int) async {
        target = nil
        await writer?.value
        guard round == mine else { return }
        var text = made, made = result
        // The words as they were said, in case the cleaned ones aren't what was meant.
        let kept = Rules.finish(composer?.plain(raw) ?? raw, choices: choices, place: field?.place ?? Place()).text
        // Nothing left, and nobody asked for that: the cleaning went wrong.
        if Phrase.bare(text).isEmpty, !Phrase.bare(raw).isEmpty, Phrase.bare(Quotes.write(raw)).count > 0, !Cleaner.asksToErase(raw) { (text, made) = (kept, Rules.Result(text: kept)) }
        let app = field?.place.appName ?? "iMutter", earlier = composer?.earlier ?? ""
        let said = earlier.isEmpty || !text.hasPrefix(earlier) ? text : String(text.dropFirst(earlier.count))
        let item = Dictated(app: app, raw: raw, text: said.trimmingCharacters(in: .whitespaces), seconds: seconds)
        let changed = Cleaner.reachesBack(raw) && Phrase.words(said).count < Phrase.words(raw).count
        defer { History.shared.add(item, corrections: changed ? 1 : 0); try? FileManager.default.removeItem(at: Paths.unfinished) }
        if isCaught { catcher?(text, true); end(); return }
        guard let field else { end(); return }
        did = nil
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
        let isGone = Phrase.bare(text).isEmpty, shrank = Phrase.words(kept).count >= 8 && Phrase.words(text).count * 5 < Phrase.words(kept).count * 2, wasEdited = composer?.appliedEdit == true, hasNext = next != nil
        end()
        if isGone, !sends, !hasNext {
            // "Scratch that" after an earlier dictation brings back that one, without the words that erased it.
            let back = earlier.isEmpty ? kept : earlier
            History.shared.keep(back, app: app)
            say("Took it back.", button: "Undo", lasts: 10) { self.putBack(back, field) }
        } else if wasEdited || shrank, notice == nil, kept != text, !sends, !hasNext {
            say("Edited what you said.", button: "Keep my words", lasts: shrank ? 10 : nil) { Task { if field.returnIfPossible(), await field.write(kept) { self.previous = (field, kept, Date()) } else { History.copy(kept); self.say("Copied your words instead.") } } }
        }
    }

    private func replaceSelection(_ field: TypingField, _ words: String, _ seconds: Double, _ mine: Int) async {
        let selected = field.selection
        var out = Phrase.words(selected).count <= 3 && Phrase.words(words).count <= 3 && !Phrase.matches(#"\b(make|delete|remove|bold|caps|uppercase|lowercase|capital|fix|shorter|longer|emoji|translate|turn|list)\b"#, words) ? words : (try? await Editor.edit(selected, spoken: words))
        guard round == mine else { return }
        // Only words that ask for it can make the selected text disappear.
        if out?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true, !Phrase.matches(#"\b(delete|remove|erase|clear|cut|get rid|take (it|this|that|them) (out|away)|scratch|strike|undo)\b"#, words) { out = nil }
        if var new = out {
            // A replacement inside a sentence matches the capitals and ending of what it replaces.
            if let last = new.last, ".".contains(last), selected.last != last, Phrase.words(new).count <= 6 { new.removeLast() }
            if selected.first?.isLowercase == true, let first = new.first, first.isUppercase, !Rules.isProper(String(new.prefix { $0.isLetter })), Phrase.words(new).count <= 6 { new = first.lowercased() + new.dropFirst() }
            var place = field.place
            place.before = nil
            place.after = nil
            out = Rules.finish(new, choices: Choices(from: choices, keepingStyle: false), place: place, clipboard: clipboard).text
        }
        guard let out, field.returnIfPossible(), await field.replaceSelection(with: out) else { if let out { History.copy(out) }; fail(out == nil ? "Couldn’t change the selected text. It’s still how it was." : "Couldn’t change the selected text. The new version is copied."); return }
        History.shared.add(Dictated(app: field.place.appName, raw: words, text: out, seconds: seconds), corrections: 0)
        previous = (field, out, Date())
        end()
        say(out.isEmpty ? "Deleted the selected text." : out, title: out.isEmpty ? "" : "Changed to", button: "Undo") { Task { if field.returnIfPossible() { await field.write(selected) } } }
    }

    private func end(quietly: Bool = false) {
        isObeying = false
        state = .idle
        isHandsFree = false
        endsOnQuiet = false
        // Someone is already talking again, so the microphone stays on and there's no sound for it to hear.
        if let next { self.next = nil; return begin(next) }
        closeMicrophone()
        Hush.end()
        Music.resume()
        if !quietly { Chime.play(.stop) }
        HotkeyCenter.shared.reset()
    }

    // MARK: Live typing

    private func showLive() {
        guard state == .listening, let composer else { return }
        try? composer.plain.write(to: Paths.unfinished, atomically: true, encoding: .utf8)
        let raw = isLiteral ? composer.plain : composer.text
        let text = Rules.finish(raw, choices: choices, place: field?.place ?? Place(), clipboard: clipboard, isFinal: false, literal: isLiteral).text
        if isCaught { catcher?(text, false); return }
        guard let field else { return }
        if !field.selection.isEmpty { caption = composer.plain; return }
        guard !choices.thinkOutLoud || isLiteral else {
            caption = Rules.finish(composer.settled, choices: choices, place: field.place, clipboard: clipboard, isFinal: false).text.trimmingCharacters(in: .whitespaces)
            return
        }
        type(text)
    }

    private func shape(_ composer: Composer, _ place: Place, _ c: Choices) {
        composer.makesParagraphs = !isCaught && Rules.wantsParagraphs(place, c)
        composer.isFormal = !isCaught && Rules.styleFor(place, c)?.feel == .formal
    }

    /// The speaker stopped for a moment, so what's finished gets typed. Then nothing moves until the next stop.
    private func printSoFar(_ mine: Int) {
        let c = choices
        guard printing == nil, c.thinkOutLoud, !isLiteral, !isCaught, let field, field.selection.isEmpty, let composer else { return }
        guard composer.plain != printedFrom else { return }
        printedFrom = composer.plain
        shape(composer, field.place, c)
        printing = Task {
            defer { printing = nil }
            // An order isn't typed, and nor is a "send it" that may be one.
            let words = composer.plain
            if recent != nil, Order.soundsSorry(words) || Order.regrets(words) != nil { return }
            if let found = Order.read(words, around), c.doesOrders || found == [.move(.enter)] { return }
            if c.doesOrders, Order.isUnclear(words, around) || Order.isBeginning(words, around) { return }
            let text = await composer.printable { Spoken.beforeEnter($0, sendIt: c.sendIt, pressEnter: c.pressesEnter) ?? Spoken.maybeEnter($0, sendIt: c.sendIt, pressEnter: c.pressesEnter)?.before ?? $0 }
            guard let text else { return }
            // Talking again, or done: this isn't the moment any more.
            guard round == mine, state == .listening, quiet >= 0.8, !Task.isCancelled else { return }
            let out = Rules.finish(text, choices: c, place: field.place, clipboard: clipboard).text
            guard !out.isEmpty, out != field.typed else { return }
            composer.didPrint(text)
            type(out)
        }
    }

    private func type(_ text: String) {
        target = text
        guard writer == nil, let field else { return }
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

    /// `stays` until the button is pressed or someone talks.
    func say(_ text: String, title: String = "", button: String? = nil, lasts: Double? = nil, stays: Bool = false, action: (() -> Void)? = nil) {
        let new = Notice(title: title, text: text, button: button)
        notice = new
        noticeAction = action
        hideNotice?.cancel()
        guard !stays else { return }
        hideNotice = Task { try? await Task.sleep(for: .seconds(lasts ?? (button == nil ? 3.5 : 6)))
            // Not while someone's about to click it.
            while !Task.isCancelled, Overlay.shared.isOver { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled, notice?.id == new.id { notice = nil; if state == .error { state = .idle } } }
    }

    func fail(_ text: String, action: (() -> Void)? = nil) {
        round += 1
        isObeying = false
        loop?.cancel()
        // The next words are already being said, and they shouldn't go down with these.
        if next != nil { end(quietly: true); if state == .listening { say(text) }; return }
        closeMicrophone()
        Hush.end()
        Music.resume()
        HotkeyCenter.shared.reset()
        state = .error
        Chime.play(.error)
        say(text, button: action == nil ? nil : "Fix", action: action)
    }

    /// Puts a message away without doing what its button does.
    func hush() { hideNotice?.cancel(); noticeAction = nil; notice = nil }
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
