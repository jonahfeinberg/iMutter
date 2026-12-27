import SwiftUI

@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    enum Page: String, CaseIterable {
        case general = "General", talking = "Talking", cleanup = "Cleanup", style = "Writing style", words = "Names & words", snippets = "Snippets", bubble = "Bubble", models = "Models", privacy = "Privacy", plugins = "Plugins", stats = "Stats", about = "About"
        var icon: String {
            switch self {
            case .general: "gearshape"; case .talking: "mic"; case .cleanup: "wand.and.stars"; case .style: "pencil"; case .words: "character.book.closed"; case .snippets: "text.append"
            case .bubble: "bubble"; case .models: "cube"; case .privacy: "lock.shield"; case .plugins: "puzzlepiece.extension"; case .stats: "chart.bar"; case .about: "info.circle"
            }
        }
    }
    @Observable final class Model { var page = Page.general }
    let model = Model()
    private var window: NSWindow?

    func show(_ page: Page? = nil) {
        if let page { model.page = page }
        if window == nil {
            window = glassWindow("iMutter settings", size: .init(width: 820, height: 600), SettingsView(model: model))
            window?.contentMinSize = .init(width: 720, height: 460)
        }
        window?.appearance = look
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    var look: NSAppearance? { switch Settings.shared.choices.look { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) } }
    func close() { window?.close() }
    func updateLook() { window?.appearance = look }
}

private struct SettingsView: View {
    @Bindable var model: SettingsWindow.Model
    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsWindow.Page.allCases, id: \.self) { page in
                    Button { model.page = page } label: {
                        Label { Text(page.rawValue) } icon: { Image(systemName: page.icon).frame(width: 18) }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
                            .foregroundStyle(model.page == page ? .white : .primary)
                            .background(model.page == page ? accent : .clear, in: .rect(cornerRadius: 10)).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityAddTraits(model.page == page ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.top, 42).padding(.bottom, 10).frame(width: 196)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(model.page.rawValue).font(.system(size: 21, weight: .semibold))
                    PageView(page: model.page)
                }.padding(.horizontal, 20).padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
            }.id(model.page)
        }.padding(10)
    }
}

private struct PageView: View {
    let page: SettingsWindow.Page
    @State private var settings = Settings.shared
    var body: some View {
        switch page {
        case .general: General(c: $settings.choices)
        case .talking: Talking(c: $settings.choices)
        case .cleanup: CleanupPage(c: $settings.choices)
        case .style: StylePage(c: $settings.choices)
        case .words: WordsPage(c: $settings.choices)
        case .snippets: SnippetsPage(c: $settings.choices)
        case .bubble: BubblePage(c: $settings.choices)
        case .models: ModelsPage(c: $settings.choices)
        case .privacy: PrivacyPage(c: $settings.choices)
        case .plugins: PluginsPage(c: $settings.choices)
        case .stats: StatsPage()
        case .about: AboutPage()
        }
    }
}

private struct General: View {
    @Binding var c: Choices
    @State private var login = LoginItem.isOn
    var body: some View {
        Card(title: "Shortcuts") {
            Row(title: "Talk", about: "Hold to talk. Let go to finish.") { Keys(keys: ["Fn", "Space"]) }
            Row(title: "Hands-free", about: "Tap twice to start, once to stop. Esc cancels.") { Keys(keys: ["Fn", "Space", "×2"]) }
            Row(title: "Literal", about: "Types exactly what you say.") { Keys(keys: ["Fn", "Shift", "Space"]) }
        }
        Card(title: "App") {
            Switch("Open at login", on: $login).onChange(of: login) { LoginItem.set(login); login = LoginItem.isOn }
            MicrophonePick(c: $c)
            Switch("Pause music while I talk", "Skipped when you’re wearing headphones or on a call.", on: $c.pausesMusic)
            Pick("Sounds", $c.sounds).onChange(of: c.sounds) { Chime.play(.start) }
            Pick("Appearance", $c.look).onChange(of: c.look) { SettingsWindow.shared.updateLook() }
            Row(title: "Setup guide", about: "Go through permissions and choices again.") { Button("Replay") { SetupWindow.shared.show() } }
        }
    }
}

struct MicrophonePick: View {
    @Binding var c: Choices
    var body: some View {
        Pick("Microphone", "", $c.microphone, [("", "Same as my Mac")] + AudioDevices.inputs().map { ($0.uid, $0.name) } + (c.microphone.isEmpty || AudioDevices.inputs().contains { $0.uid == c.microphone } ? [] : [(c.microphone, "Not connected")]))
    }
}

private struct Talking: View {
    @Binding var c: Choices
    var body: some View {
        Card(title: "While you talk") {
            Switch("Fix “wait, I meant…” as I go", on: $c.fixesCorrections)
            Switch("Voice edits", "“Scratch that”, “change Tuesday to Thursday”, or select text and say how to change it.", on: $c.voiceEdits)
            Switch("Think out loud", "Waits until you finish, then writes your final version. Slower.", on: $c.thinkOutLoud)
            Switch("Literal mode", "Always type exactly what I say.", on: $c.literal)
            Switch("Hear quiet speech", "Boosts your voice when you whisper.", on: $c.whisper)
        }
        VoiceCard(c: $c)
        SendItCard(c: $c)
    }
}

private struct VoiceCard: View {
    @Binding var c: Choices
    @State private var taught = false
    @State private var progress: Double?
    @State private var problem = ""
    var body: some View {
        Card(title: "Your voice") {
            Switch("Only listen to me", taught ? "Ignores other people talking nearby." : "Teach iMutter your voice first.", on: $c.onlyMyVoice).disabled(!taught)
            Row(title: taught ? "Voice sample" : "Teach my voice", about: progress != nil ? "Read anything out loud until the bar fills." : problem.isEmpty ? "Takes 12 seconds and stays on this Mac." : problem) {
                if let progress { ProgressView(value: progress).frame(width: 120) } else {
                    HStack { if taught { Button("Forget") { Task { await Voice.shared.forget(); taught = false; c.onlyMyVoice = false } } }; Button(taught ? "Redo" : "Start") { Task { await teach() } } }
                }
            }
        }.task { taught = await Voice.shared.isTaught }
    }

    private func teach() async {
        problem = ""
        progress = 0
        defer { progress = nil }
        guard await Downloads.shared.getVoice() else { problem = "Couldn’t download the voice model. Check your internet."; return }
        let microphone = Microphone()
        var heard: [Float] = []
        do { try await microphone.start(device: c.microphone) } catch { problem = "The microphone didn’t start."; return }
        while heard.count < 16000 * 12 {
            try? await Task.sleep(for: .milliseconds(100))
            let new = microphone.take()
            if microphone.level > 0.15 { heard += new }  // Quiet moments don't count.
            progress = min(Double(heard.count) / 192_000, 1)
            if Task.isCancelled { break }
        }
        microphone.stop()
        taught = await Voice.shared.learn(heard)
        if taught { c.onlyMyVoice = true } else { problem = "That didn’t work. Try again somewhere quieter." }
    }
}

struct SendItCard: View {
    @Binding var c: Choices
    var body: some View {
        Card(title: "Send it") {
            Switch("Say “send it” to press Return", "Only works at the very end of what you say.", on: $c.sendIt)
            if c.sendIt {
                Pick("Works in", "", $c.sendItEverywhere, [(true, "All apps"), (false, "Only apps I choose")])
                if !c.sendItEverywhere {
                    ForEach(c.sendItApps, id: \.self) { id in Row(title: Apps.name(id)) { Button("Remove") { c.sendItApps.removeAll { $0 == id } } } }
                    Row(title: "Add an app") { Button("Choose…") { if let id = Apps.choose(), !c.sendItApps.contains(id) { c.sendItApps.append(id) } } }
                }
            }
        }
    }
}

@MainActor
enum Apps {
    static func name(_ id: String) -> String { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? (id == "com.hnc.Discord" ? "Discord" : id) }
    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        return panel.runModal() == .OK ? panel.url.flatMap { Bundle(url: $0)?.bundleIdentifier } : nil
    }
}

private struct CleanupPage: View {
    @Binding var c: Choices
    var body: some View {
        Card(title: "Fix") {
            Pick("Filler words", "um, uh, like, you know", $c.fillers)
            Switch("Final check when I let go", "One last pass over everything you said, if it needs it.", on: $c.finalCheck)
            Switch("Spoken lists become bullets", on: $c.lists)
        }
        Card(title: "Convert") {
            Switch("Emoji by description", "“Melting face emoji” → 🫠", on: $c.emoji)
            Switch("Math and symbols", "“X squared” → x²", on: $c.math)
            Switch("Dates, times and money", "“Seven thirty PM” → 7:30 PM", on: $c.dates)
            Pick("Code words", "“Camel case user name” → userName", $c.code)
        }
    }
}

struct StylesCard: View {
    @Binding var c: Choices
    var body: some View {
        Card(title: "How would you type these?") {
            ForEach($c.styles) { $style in
                VStack(alignment: .leading, spacing: 5) {
                    Text("To \(style.name == "Friends" ? "a friend" : style.name == "Email" ? "someone by email" : "a teacher or your boss"): yes, I’m free, what time?").font(.system(size: 12)).foregroundStyle(.secondary)
                    TextField(style.name, text: $style.example).textFieldStyle(.roundedBorder)
                }.padding(.horizontal, 15).padding(.vertical, 10)
            }
        }
        Text("iMutter copies your capitals, commas, apostrophes and last period. It never changes your words.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 4)
    }
}

private struct StylePage: View {
    @Binding var c: Choices
    var body: some View {
        StylesCard(c: $c)
        Card(title: "Which style where") {
            ForEach(c.styleForApp.keys.sorted(), id: \.self) { id in
                Row(title: Apps.name(id)) {
                    HStack {
                        Picker(Apps.name(id), selection: Binding { c.styleForApp[id] ?? c.otherStyle } set: { c.styleForApp[id] = $0 }) { ForEach(c.styles) { Text($0.name).tag($0.name) } }.labelsHidden().fixedSize()
                        Button("Remove", systemImage: "minus.circle") { c.styleForApp[id] = nil }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
            Pick("Everything else", "", $c.otherStyle, c.styles.map { ($0.name, $0.name) })
            Row(title: "Add an app") { Button("Choose…") { if let id = Apps.choose() { c.styleForApp[id] = c.otherStyle } } }
        }
    }
}

private struct WordsPage: View {
    @Binding var c: Choices
    @State private var new = ""
    @State private var listening: UUID?
    var body: some View {
        Card(title: "Always spell these right") {
            ForEach(c.words) { word in
                Row(title: word.word, about: listening == word.id ? "Listening. Say it once…" : word.heardAs.isEmpty ? "Say it so iMutter knows how it sounds to the speech model." : "Also heard as " + word.heardAs.map { "“\($0)”" }.joined(separator: ", ")) {
                    HStack {
                        Button("Say it") { say(word) }.disabled(listening != nil)
                        Button("Remove", systemImage: "minus.circle") { c.words.removeAll { $0.id == word.id } }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
            HStack { TextField("Add a name or word", text: $new).textFieldStyle(.roundedBorder).onSubmit(add); Button("Add", action: add).disabled(new.trimmingCharacters(in: .whitespaces).isEmpty) }.padding(.horizontal, 15).padding(.vertical, 10)
        }
        Card(title: "Learning") {
            Switch("Learn from my fixes", "If you correct a name by hand, iMutter remembers it.", on: $c.learnsFromFixes)
            Switch("Use nearby text", "Reads names around your cursor to spell them right. Nothing is saved.", on: $c.usesNearbyText)
        }
    }

    private func add() {
        let word = new.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty, !c.words.contains(where: { $0.word == word }) else { return }
        c.words.append(KnownWord(word: word))
        new = ""
    }

    private func say(_ word: KnownWord) {
        listening = word.id
        Task {
            defer { listening = nil }
            let microphone = Microphone()
            guard (try? await microphone.start(device: c.microphone)) != nil else { return }
            try? await Task.sleep(for: .seconds(2.4))
            let sound = microphone.take()
            microphone.stop()
            guard let heard = try? await SpeechEngine.shared.transcribe(sound) else { return }
            let clean = heard.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            // A common word on its own would be replaced everywhere, so only keep unusual ones.
            guard !clean.isEmpty, clean.lowercased() != word.word.lowercased(), clean.contains(" ") || Rules.isProper(clean), let i = c.words.firstIndex(where: { $0.id == word.id }), !c.words[i].heardAs.contains(clean) else { return }
            c.words[i].heardAs.append(clean)
        }
    }
}

private struct SnippetsPage: View {
    @Binding var c: Choices
    var body: some View {
        Card(title: "Say this, get that") {
            ForEach($c.snippets) { $s in
                HStack {
                    TextField("When I say", text: $s.say).frame(width: 150)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    TextField("Type this", text: $s.get, axis: .vertical)
                    Button("Remove", systemImage: "minus.circle") { c.snippets.removeAll { $0.id == s.id } }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }.textFieldStyle(.roundedBorder).padding(.horizontal, 15).padding(.vertical, 8)
            }
            Row(title: "New snippet") { Button("Add") { c.snippets.append(Snippet(say: "", get: "")) } }
        }
        Text("Put blanks in [brackets]. The first one is selected after typing, so you can fill it in.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 4)
    }
}

private struct BubblePage: View {
    @Binding var c: Choices
    @State private var state = Dictation.State.listening
    var body: some View {
        VStack(spacing: 10) {
            BubblePreview(state: state, size: 64).id(c.bend)
            Picker("Preview", selection: $state) { Text("Listening").tag(Dictation.State.listening); Text("Thinking").tag(Dictation.State.thinking); Text("Error").tag(Dictation.State.error) }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }.padding(.vertical, 14).frame(maxWidth: .infinity).background(LinearGradient(colors: [.cyan.opacity(0.35), .purple.opacity(0.35), .orange.opacity(0.35)], startPoint: .leading, endPoint: .trailing), in: .rect(cornerRadius: 16))
        Card(title: "Look") {
            Switch("Show the bubble", "While listening, thinking, or if something’s wrong.", on: $c.showsBubble)
            Pick("Glass", "How much it bends what’s behind it.", $c.bend)
            Pick("Where", $c.corner)
            Pick("Size", $c.size)
            Switch("Changed words shimmer", "In apps that say where their text is.", on: $c.shimmer)
        }
    }
}

private struct ModelsPage: View {
    @Binding var c: Choices
    @State private var d = Downloads.shared
    @State private var loaded = false
    var body: some View {
        Card(title: "On this Mac") {
            Row(title: "Listening", about: "Parakeet by NVIDIA, about 465 MB.") { DownloadStatus(status: d.speech, get: d.getSpeech) }
            Row(title: "Understanding", about: "Gemma 4 by Google, 5.2 GB. A smaller one is planned.") { DownloadStatus(status: d.language, get: d.getLanguage) }
        }
        Card(title: "Memory") {
            Pick("Unload when idle", "Frees about 5.5 GB. The next use takes a moment longer.", $c.unloadMinutes, [(1, "After 1 minute"), (10, "After 10 minutes"), (60, "After 1 hour"), (0, "Never")])
            Switch("Unload on low battery", on: $c.unloadsOnLowBattery)
            Row(title: "Right now", about: loaded ? "Gemma is loaded." : "Gemma isn’t loaded.") { Button(loaded ? "Unload" : "Load") { Task { if loaded { await LanguageModel.shared.unload() } else { try? await LanguageModel.shared.load() }; loaded = await LanguageModel.shared.isLoaded } }.disabled(d.language != .ready) }
        }.task { while !Task.isCancelled { loaded = await LanguageModel.shared.isLoaded; try? await Task.sleep(for: .seconds(2)) } }
    }
}

private struct PrivacyPage: View {
    @Binding var c: Choices
    @State private var tick = 0
    var body: some View {
        Card(title: "Your words") {
            Row(title: "Nothing you say leaves this Mac", about: "The internet is only used to download models and when you press Check for updates.") { Label("Private", systemImage: "lock.fill").foregroundStyle(.green) }
            Pick("Keep history", "", $c.history).onChange(of: c.history) { History.shared.tidy() }
            Row(title: "Clear history", about: "Removes recent dictations now.") { Button("Clear") { History.shared.clear() } }
            Switch("Turn off in password fields", on: $c.skipsPasswords)
        }
        Card(title: "Mistakes") {
            Row(title: "Mistake file", about: "“That was wrong” in the menu saves the mistake here. Nothing is sent automatically. You can email it to jonah@jonahfeinberg.com if you want; read it first and take out anything private.") {
                Button("Open") { if !FileManager.default.fileExists(atPath: Paths.mistakes.path) { try? "".write(to: Paths.mistakes, atomically: true, encoding: .utf8) }; NSWorkspace.shared.open(Paths.mistakes) }
            }
        }
        Card(title: "Permissions") {
            Row(title: "Microphone", about: "To hear you.") { if MicrophoneAccess.isAllowed { Text("Allowed").foregroundStyle(.secondary) } else { Button("Allow") { SetupWindow.shared.show(onlyMissing: true) } } }
            Row(title: "Accessibility", about: "To notice Fn-Space and type for you.") { if AX.isAllowed { Text("Allowed").foregroundStyle(.secondary) } else { Button("Allow") { SetupWindow.shared.show(onlyMissing: true) } } }
        }.id(tick).task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); tick += 1 } }
    }
}

private struct PluginsPage: View {
    @Binding var c: Choices
    @State private var all = Plugin.all()
    var body: some View {
        Card(title: "Installed") {
            ForEach(all) { p in Switch(p.info.name, p.info.about ?? "", on: Binding { c.pluginsOn.contains(p.id) } set: { on in c.pluginsOn.removeAll { $0 == p.id }; if on { c.pluginsOn.append(p.id) } }) }
            Row(title: all.isEmpty ? "No plugins yet" : "Plugins folder", about: "Each plugin is a folder with a script that changes your finished text. Only turn on ones you trust: they can do anything a program can.") {
                HStack { Button("Reload") { all = Plugin.all() }; Button("Open folder") { NSWorkspace.shared.open(Paths.plugins) } }
            }
        }
        Card(title: "Shortcuts app") {
            Switch("Let Shortcuts start iMutter", "Add “Open URLs” with imutter://toggle, imutter://start or imutter://stop. Links on web pages could use these too, so leave it off if you don’t need it.", on: $c.allowsShortcuts)
        }
    }
}

private struct StatsPage: View {
    @State private var h = History.shared
    var body: some View {
        let t = h.totals, saved = max(0, Double(t.words) / 40 * 60 - t.seconds)
        Card(title: "So far") {
            number("Words spoken", "", t.words.formatted())
            number("Time saved", "Compared with typing 40 words a minute.", Duration.seconds(saved).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
            number("Speaking speed", "", t.seconds > 5 ? "\(Int(Double(t.words) / t.seconds * 60)) words a minute" : "Not yet")
        }
        Card(title: "Fun facts") {
            number("Most used word", "Not counting words like “the”.", t.wordCounts.max { $0.value < $1.value }.map { "“\($0.key)”" } ?? "Not yet")
            number("Most used letter", "", t.letters.max { $0.value < $1.value }?.key ?? "Not yet")
            number("Most used emoji", "", t.emoji.max { $0.value < $1.value }?.key ?? "Not yet")
            number("Times you changed your mind", "", t.corrections.formatted())
            Row(title: "Start over") { Button("Reset stats") { h.clearStats() } }
        }
    }
    private func number(_ title: String, _ about: String, _ value: String) -> some View { Row(title: title, about: about) { Text(value).font(.system(size: 15)).monospacedDigit() } }
}

private struct AboutPage: View {
    @State private var u = Updates.shared
    var body: some View {
        Card(title: "iMutter") {
            Row(title: "Version") { Text(Updates.version) }
            Row(title: "Updates", about: u.message.isEmpty ? "From GitHub, only when you ask." : u.message) { HStack { if let page = u.found { Button("Get it") { NSWorkspace.shared.open(page) } }; Button("Check for updates") { u.check() } } }
            Row(title: "Contact") { Text("jonah@jonahfeinberg.com").textSelection(.enabled) }
            Row(title: "License", about: "Free and open source.") { Text("MIT") }
        }
    }
}
