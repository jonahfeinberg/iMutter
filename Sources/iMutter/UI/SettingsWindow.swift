import SwiftUI

@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    enum Page: String, CaseIterable {
        case general = "General", talking = "Talking", assistant = "Assistant", transcribe = "Transcribe", cleanup = "Cleanup", style = "Writing style", words = "Names & words", snippets = "Snippets", bubble = "On screen", sounds = "Sounds", models = "Models", privacy = "Privacy", plugins = "Plugins", stats = "Stats", about = "About"
        var icon: String {
            switch self {
            case .general: "gearshape"; case .talking: "mic"; case .assistant: "hand.wave"; case .transcribe: "waveform"; case .cleanup: "wand.and.stars"; case .style: "pencil"; case .words: "character.book.closed"; case .snippets: "text.append"
            case .bubble: "rectangle.righthalf.inset.filled"; case .sounds: "speaker.wave.2"; case .models: "cube"; case .privacy: "lock.shield"; case .plugins: "puzzlepiece.extension"; case .stats: "chart.bar"; case .about: "info.circle"
            }
        }
    }
    @Observable final class Model {
        var page = Page.general
        /// What's typed in the search box, and the setting that was picked from what it found.
        var search = ""
        var found = ""
    }
    let model = Model()
    private var window: NSWindow?

    func show(_ page: Page? = nil, quietly: Bool = false) {
        if let page { model.page = page; model.search = "" }
        if window == nil {
            window = appWindow("iMutter settings", size: .init(width: 920, height: 720), SettingsView(model: model))
            window?.contentMinSize = .init(width: 800, height: 680)
            // Closing or shrinking the window keeps its page around, so the page doesn't know to put the shape away.
            for (name, isGone) in [(NSWindow.willCloseNotification, true), (NSWindow.didMiniaturizeNotification, true), (NSWindow.didDeminiaturizeNotification, false)] {
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in MainActor.assumeIsolated { Overlay.shared.isPreviewing = !isGone && self.model.page == .bubble } }
            }
        }
        if let window { Windows.shared.show(window, quietly: quietly) }
        if model.page == .bubble { Overlay.shared.isPreviewing = true }
    }

    func close() { window?.close() }
    var isOpen: Bool { window?.isVisible == true }
}

private struct SettingsView: View {
    @Bindable var model: SettingsWindow.Model
    @Environment(\.accessibilityReduceMotion) private var calm
    @FocusState private var isSearching: Bool
    private var isFinding: Bool { !model.search.trimmingCharacters(in: .whitespaces).isEmpty }
    private static let groups: [[SettingsWindow.Page]] = [[.general, .talking, .assistant, .transcribe, .cleanup, .style], [.words, .snippets, .bubble, .sounds], [.models, .privacy, .plugins, .stats, .about]]
    private static let wide: CGFloat = 204, tall: CGFloat = 33, gap: CGFloat = 12, start: CGFloat = 92
    /// How far down a page's name is.
    private static func top(_ page: SettingsWindow.Page) -> CGFloat {
        var y = start
        for group in groups { if let i = group.firstIndex(of: page) { return y + CGFloat(i) * tall }; y += CGFloat(group.count) * tall + gap }
        return start
    }
    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.black
                // The same shape as the one on the edge of the screen, but it's the page flowing into the black.
                EdgeShape(side: .right, wide: Self.wide - 10, tall: Self.tall, top: 20).fill(paper).frame(width: Self.wide, height: Self.tall + 40).offset(y: Self.top(model.page) - 20).opacity(isFinding ? 0 : 1)
                    .animation(calm ? nil : .spring(duration: 0.42, bounce: 0.16), value: model.page)
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(Self.groups, id: \.self) { pages in VStack(spacing: 0) { ForEach(pages, id: \.self) { SideRow(page: $0, isOn: model.page == $0 && !isFinding, tall: Self.tall) { model.search = ""; model.page = $0 } } } }
                }.padding(.leading, 10).padding(.top, Self.start)
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.62))
                    TextField("Search", text: $model.search, prompt: Text("Search settings").foregroundStyle(.white.opacity(0.62))).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(.white).tint(.white).focused($isSearching)
                        .onSubmit { if let first = Finder.find(model.search).first { open(first) } }.onExitCommand { model.search = ""; isSearching = false }
                    if !model.search.isEmpty { Button("Clear", systemImage: "xmark.circle.fill") { model.search = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.white.opacity(0.62)) }
                }.padding(.horizontal, 10).frame(height: 30).background(.white.opacity(isSearching ? 0.22 : 0.14), in: .rect(cornerRadius: 9)).padding(.horizontal, 12).padding(.top, 48)
                HStack(spacing: 4) { Text("Made by").foregroundStyle(.white.opacity(0.62)); Link("Jonah Feinberg", destination: URL(string: "https://jonahfeinberg.com")!).foregroundStyle(.white).pointerStyle(.link) }.font(.system(size: 12.5)).padding(.leading, 22).padding(.bottom, 18).frame(maxHeight: .infinity, alignment: .bottomLeading)
            }.frame(width: Self.wide).frame(maxHeight: .infinity).clipped()
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        Text(isFinding ? "Search" : model.page.rawValue).font(brand(34)).tracking(-0.9).accessibilityAddTraits(.isHeader)
                        if isFinding { FoundList(found: Finder.find(model.search), open: open) } else { PageView(page: model.page).buttonStyle(QuietButton(small: true)).environment(\.foundSetting, model.found) }
                    }.frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 38).padding(.top, 40).padding(.bottom, 38).frame(maxWidth: .infinity)
                }.id(isFinding ? "search" : model.page.rawValue).transition(.opacity.animation(.easeOut(duration: 0.16)))
                    .task(id: model.found) {
                        guard !model.found.isEmpty else { return }
                        // The page has to be there first.
                        try? await Task.sleep(for: .milliseconds(180))
                        withAnimation(calm ? nil : .smooth(duration: 0.35)) { scroller.scrollTo("setting " + model.found, anchor: .center) }
                        try? await Task.sleep(for: .seconds(2.2))
                        if !Task.isCancelled { withAnimation(.easeOut(duration: 0.5)) { model.found = "" } }
                    }
            }
        }.animation(.easeOut(duration: 0.16), value: model.page)
            .background { Button("Search settings") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
    }
    private func open(_ item: Finder.Item) {
        isSearching = false
        (model.page, model.search, model.found) = (item.page, "", item.title)
    }
}

private struct SideRow: View {
    let page: SettingsWindow.Page, isOn: Bool, tall: CGFloat, pick: (SettingsWindow.Page) -> Void
    @State private var hovers = false
    var body: some View {
        Button { pick(page) } label: {
            HStack(spacing: 10) { Image(systemName: page.icon).font(.system(size: 13.5, weight: .medium)).frame(width: 20); Text(page.rawValue).font(brand(15.5, isOn ? .semibold : .medium)) }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: tall)
                .foregroundStyle(isOn ? ink : .white.opacity(hovers ? 1 : 0.78)).contentShape(.rect)
        }.buttonStyle(.plain).pointerStyle(.link).onHover { hovers = $0 }.animation(.easeOut(duration: 0.15), value: hovers).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A strip at the top of a page, showing what its settings do.
struct Banner<Content: View>: View {
    var height: CGFloat = 150
    @ViewBuilder var content: Content
    var body: some View { ZStack { Sky(); content }.frame(height: height).frame(maxWidth: .infinity).clipShape(.rect(cornerRadius: 16)) }
}

/// A line being said and what it turns into, in a banner.
private struct BannerText: View {
    let examples: [Example]
    var follows = true
    var body: some View { Banner(height: 138) { SpokenShow(examples: examples, follows: follows, quoteSize: 15.5) { $0.frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading) }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 26).padding(.top, 14) } }
}

struct StyleQuiz: View {
    @Binding var c: Choices
    @Binding var shown: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Segments(title: "Kind of app", value: $shown, options: c.styles.map { ($0.name, $0.name) }, icons: ["message", "envelope", "doc.text"])
            if let i = c.styles.firstIndex(where: { $0.name == shown }) {
                Text(WritingStyle.phrase).font(.system(size: 14)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true)
                TextField("Retype the sentence your way", text: $c.styles[i].example, axis: .vertical).lineLimit(3...5).font(.system(size: 15)).textFieldStyle(PlainField())
                HStack(spacing: 8) {
                    ForEach([("Proper", WritingStyle.phrase), ("Relaxed", WritingStyle.relaxed), ("all lowercase", WritingStyle.lowercase)], id: \.0) { name, example in Button(name) { c.styles[i].example = example }.buttonStyle(QuietButton(small: true)) }
                }
                Learned(style: c.styles[i]).padding(.top, 2)
            }
        }
    }
}

/// What iMutter noticed in the example.
private struct Learned: View {
    let style: WritingStyle
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if style.isEmpty { Text("Retype the whole sentence so iMutter can learn from it.").foregroundStyle(faint) } else {
                LazyVGrid(columns: [.init(.flexible(), alignment: .leading), .init(.flexible(), alignment: .leading)], alignment: .leading, spacing: 7) {
                    ForEach(style.learned, id: \.0) { name, on in Label { Text(name).foregroundStyle(on ? ink : faint) } icon: { Image(systemName: on ? "checkmark" : "minus").foregroundStyle(on ? mark : faint).frame(width: 14) } }
                    Label { Text("Times like \(style.clockExample)") } icon: { Image(systemName: "clock").foregroundStyle(mark).frame(width: 14) }
                    ForEach(style.swaps.sorted { $0.key < $1.key }, id: \.key) { from, to in Label { Text("“\(from)” becomes “\(to)”") } icon: { Image(systemName: "arrow.right").foregroundStyle(mark).frame(width: 14) } }
                }
            }
        }.font(.system(size: 13))
    }
}

/// Short ways to write common phrases. Tap one to use it, and change the short form if yours is different.
struct ShorthandPicker: View {
    @Binding var style: WritingStyle
    @State private var phrase = ""
    @State private var short = ""
    @State private var showsAll = ProcessInfo.processInfo.environment["IMUTTER_ALL"] != nil
    @State private var search = ""
    private static let usual: Set<String> = ["because", "I don’t know", "to be honest", "not gonna lie", "right now", "oh my god", "what the f***", "though", "by the way", "on my way"]
    private var all: [(String, String)] {
        let known = Set(WritingStyle.shorthand.map(\.0))
        return (style.short ?? [:]).filter { !known.contains($0.key) }.sorted { $0.key < $1.key } + WritingStyle.shorthand
    }
    /// Everything that matches the search, sorted into kinds.
    private var groups: [(String, [(String, String)])] {
        let known = Set(WritingStyle.shorthand.map(\.0)), words = search.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "'", with: "’")
        let mine = (style.short ?? [:]).filter { !known.contains($0.key) }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        return ([("Yours", mine)] + WritingStyle.shorthandGroups.map { ($0.name, $0.forms) }).compactMap { name, forms in
            let found = words.isEmpty ? forms : forms.filter { $0.0.localizedCaseInsensitiveContains(words) || (style.short?[$0.0] ?? $0.1).localizedCaseInsensitiveContains(words) }
            return found.isEmpty ? nil : (name, found)
        }
    }
    private func grid(_ forms: [(String, String)]) -> some View { LazyVGrid(columns: [.init(.adaptive(minimum: 184), spacing: 8)], spacing: 8) { ForEach(forms, id: \.0) { long, usual in tile(long, usual) } } }
    /// The ones in use, and enough common ones to fill a few rows.
    private var some: [(String, String)] {
        let picked = Set((style.short ?? [:]).keys)
        var left = max(0, 9 - picked.count)
        return all.filter { if picked.contains($0.0) { return true }; guard Self.usual.contains($0.0) else { return false }; left -= 1; return left >= 0 }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button("Use the usual ones") { withAnimation { var new = style.short ?? [:]; for (long, s) in WritingStyle.shorthand where Self.usual.contains(long) && new[long] == nil { new[long] = s }; style.short = new } }
                Button("Clear") { withAnimation { style.short = nil } }.disabled(style.short?.isEmpty != false)
            }.buttonStyle(QuietButton(small: true))
            if showsAll {
                TextField("Search \(all.count) short forms", text: $search).textFieldStyle(PlainField())
                ForEach(groups, id: \.0) { name, forms in
                    VStack(alignment: .leading, spacing: 8) { Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(faint); grid(forms) }.padding(.top, 4)
                }
                if groups.isEmpty { Text("Nothing matches. You can add it yourself below.").font(.system(size: 13)).foregroundStyle(faint) }
            } else { grid(some) }
            if some.count < all.count { Button(showsAll ? "Show fewer" : "Show all \(all.count)", systemImage: showsAll ? "chevron.up" : "chevron.down") { withAnimation(.easeOut(duration: 0.22)) { showsAll.toggle() } }.buttonStyle(QuietButton(small: true)) }
            HStack(spacing: 8) {
                TextField("Your own phrase", text: $phrase)
                Image(systemName: "arrow.right").foregroundStyle(faint)
                TextField("Short", text: $short).frame(width: 84).onSubmit(add)
                Button("Add", action: add).buttonStyle(QuietButton(small: true)).disabled(phrase.trimmingCharacters(in: .whitespaces).isEmpty || short.trimmingCharacters(in: .whitespaces).isEmpty)
            }.textFieldStyle(PlainField())
        }
    }
    private func add() {
        let p = phrase.trimmingCharacters(in: .whitespaces), s = short.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, !s.isEmpty else { return }
        withAnimation { style.short = (style.short ?? [:]).merging([p: s]) { $1 } }
        phrase = ""
        short = ""
    }
    private func tile(_ long: String, _ usual: String) -> some View {
        let mine = style.short?[long], isOn = mine != nil
        return HStack(spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { var new = style.short ?? [:]; new[long] = isOn ? nil : usual; style.short = new } } label: {
                HStack(spacing: 8) {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(isOn ? ink : edge)
                    Text(long).font(.system(size: 13)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel("\(long), short form \(mine ?? usual)").accessibilityAddTraits(isOn ? .isSelected : [])
            if isOn { TextField("Short", text: Binding { mine ?? "" } set: { style.short?[long] = $0 }).textFieldStyle(.plain).font(.system(size: 13.5, weight: .semibold)).multilineTextAlignment(.trailing).frame(width: 50) } else { Text(usual).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(faint) }
        }.padding(.horizontal, 11).frame(height: 42).background(isOn ? paper : card, in: .rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(isOn ? ink : .clear, lineWidth: 1.5))
    }
}

/// Every sound at once. Click one to hear it.
struct SoundPicker: View {
    @Binding var c: Choices
    @Binding var playedAt: Date?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            group("Softer", Choices.Sounds.soft)
            group("Brighter", Choices.Sounds.bright).padding(.top, 8)
            tile(.off).padding(.top, 8)
        }
    }
    private func group(_ title: String, _ sounds: [Choices.Sounds]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(brand(16, .semibold))
            LazyVGrid(columns: [.init(.adaptive(minimum: 184), spacing: 8)], spacing: 8) { ForEach(sounds, id: \.self) { tile($0) } }
        }
    }
    private func tile(_ s: Choices.Sounds) -> some View {
        let isOn = c.sounds == s
        return Button { c.sounds = s; Chime.preview(s); playedAt = s == .off ? nil : Date() } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) { Text(s.rawValue).font(.system(size: 14, weight: .medium)).foregroundStyle(ink); Text(s.about).font(.system(size: 11.5)).foregroundStyle(faint).lineLimit(1).minimumScaleFactor(0.85) }
                Spacer(minLength: 0)
                if s == .off { Image(systemName: "speaker.slash").foregroundStyle(faint) } else { HStack(spacing: 2) { ForEach(0..<7) { i in Capsule().fill(isOn ? accent : edge.opacity(0.7)).frame(width: 2.5, height: 3 + 17 * Chime.shape(s)[i * 4]) } }.accessibilityHidden(true) }
            }.padding(.horizontal, 12).frame(height: 50).background(isOn ? paper : card, in: .rect(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? ink : .clear, lineWidth: 1.5)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// How big the bubble is, shown live on the real screen.
struct SizeRow: View {
    @Binding var c: Choices
    var body: some View {
        Row(title: "Size") {
            HStack(spacing: 11) {
                Circle().strokeBorder(faint, lineWidth: 1.5).frame(width: 9)
                Slider(value: $c.bubbleSize, in: 24...90) { Text("Size") }.labelsHidden().frame(width: 170)
                Circle().strokeBorder(faint, lineWidth: 1.5).frame(width: 19)
            }
        }
    }
}

struct MusicCard: View {
    @Binding var c: Choices
    var body: some View {
        Card {
            Switch("Mute my Mac while I talk", on: $c.mutesMac)
            Switch("Pause music too", on: $c.pausesMusic)
        }
    }
}

private struct SoundsPage: View {
    @Binding var c: Choices
    @State private var playedAt: Date?
    var body: some View {
        Banner(height: 190) { SoundStage(c: $c, playedAt: $playedAt, tall: 70) }
        SoundPicker(c: $c, playedAt: $playedAt)
        MusicCard(c: $c)
    }
}

private struct PageView: View {
    let page: SettingsWindow.Page
    @State private var settings = Settings.shared
    var body: some View {
        switch page {
        case .general: General(c: $settings.choices)
        case .talking: Talking(c: $settings.choices)
        case .assistant: AssistantPage(c: $settings.choices)
        case .transcribe: TranscribePage(model: Transcriber.shared.model)
        case .cleanup: CleanupPage(c: $settings.choices)
        case .style: StylePage(c: $settings.choices)
        case .words: WordsPage(c: $settings.choices)
        case .snippets: SnippetsPage(c: $settings.choices)
        case .bubble: BubblePage(c: $settings.choices)
        case .sounds: SoundsPage(c: $settings.choices)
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
        Banner(height: 178) { KeyStage(keys: c.talkKey) }
        KeysCard(c: $c, title: "Keys")
        LookPicker(look: $c.look)
        Card(title: "App") {
            Switch("Open at login", on: $login).onChange(of: login) { LoginItem.set(login); login = LoginItem.isOn }
            MicrophonePick(c: $c)
            Row(title: "Setup guide", about: "Go through permissions and choices again.") { Button("Replay") { SetupWindow.shared.show() } }
            Row(title: "Uninstall iMutter", about: "Removes the app and its models. It asks first.") { Button("Uninstall…") { Uninstall.ask() } }
        }
    }
}

struct MicrophonePick: View {
    @Binding var c: Choices
    var body: some View {
        Pick("Microphone", "", $c.microphone, [("", "Same as my Mac")] + AudioDevices.inputs().map { ($0.uid, $0.name) } + (c.microphone.isEmpty || AudioDevices.inputs().contains { $0.uid == c.microphone } ? [] : [(c.microphone, "Not connected")]), isLong: true)
    }
}

private struct Talking: View {
    @Binding var c: Choices
    var body: some View {
        BannerText(examples: c.fixesCorrections ? Scenes.live : Scenes.plain, follows: !c.thinkOutLoud).id("\(c.thinkOutLoud)\(c.fixesCorrections)")
        Card(title: "While you talk") {
            Switch("Fix “wait, I meant…” as I go", on: $c.fixesCorrections)
            Switch("Voice edits", "“Scratch that”, “change Tuesday to Thursday”, or select text and say how to change it.", on: $c.voiceEdits)
            Pick("When to type", c.thinkOutLoud ? "Types the finished text whenever you pause." : "Words land as you say them, then get fixed.", $c.thinkOutLoud, [(true, "Once it’s sure"), (false, "As I talk")])
            Switch("Literal mode", "Always type exactly what I say.", on: $c.literal)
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
    @State private var teaching: Task<Void, Never>?
    @State private var d = Downloads.shared
    private var isGetting: Bool { if case .downloading = d.voice { true } else { false } }
    var body: some View {
        Card(title: "Your voice") {
            Switch("Only listen to me", taught ? "Ignores other people talking nearby." : "Teach iMutter your voice first.", on: $c.onlyMyVoice).disabled(!taught)
            Row(title: "Teach my voice", about: isGetting ? "Getting a small voice model first." : progress != nil ? "Read anything out loud until the bar fills." : problem.isEmpty ? "Takes 12 seconds and stays on this Mac." : problem) {
                if let progress { HStack { ProgressView(value: { if case .downloading(let f) = d.voice { f } else { progress } }()).frame(width: 110); Button("Cancel") { teaching?.cancel() }.fixedSize() } } else {
                    HStack { if taught { Button("Forget") { Task { await Voice.shared.forget(); taught = false; c.onlyMyVoice = false } } }; Button(taught ? "Redo" : "Start") { teaching = Task { await teach() } } }
                }
            }
        }.task { taught = await Voice.shared.isTaught }
    }

    private func teach() async {
        problem = ""
        progress = 0
        defer { progress = nil }
        guard await Downloads.shared.getVoice() else { if !Task.isCancelled { problem = "Couldn’t download the voice model. Check your internet." }; return }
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
        if Task.isCancelled { return }
        taught = await Voice.shared.learn(heard)
        if taught { c.onlyMyVoice = true } else { problem = "That didn’t work. Try again somewhere quieter." }
    }
}

struct SendItCard: View {
    @Binding var c: Choices
    var title = "Sending"
    var body: some View {
        Card(title: title) {
            Switch("“Send it” sends it", "Only at the very end of what you say.", on: $c.sendIt)
            Switch("“Enter” and “press enter” do too", on: $c.pressesEnter)
            if c.sendIt || c.pressesEnter {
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
    static func name(_ id: String) -> String { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? (["com.hnc.Discord": "Discord", "net.whatsapp.WhatsApp": "WhatsApp"][id] ?? id.split(separator: ".").last.map(String.init) ?? id) }
    static func path() -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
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
        BannerText(examples: Scenes.fillers(c.fillers)).id(c.fillers)
        Card(title: "Fix") {
            Pick("Filler words", "um, uh, like, you know", $c.fillers)
            Switch("Make paragraphs", "Breaks up long dictations where the subject changes. Chats stay in one piece.", on: $c.makesParagraphs)
        }
        Card(title: "Context") {
            Switch("Understand what’s on screen", "Uses the app, website and names around you to get words right. It stays on this Mac, and nothing is saved.", on: $c.usesNearbyText)
        }
    }
}

private struct StylePage: View {
    @Binding var c: Choices
    @State private var shown = "Texting"
    var body: some View {
        if let style = c.styles.first(where: { $0.name == shown }) { Banner(height: 210) { StyleStage(style: style).frame(maxWidth: 440) } }
        VStack(alignment: .leading, spacing: 10) {
            Text("Retype this the way you would").font(brand(16, .semibold))
            StyleQuiz(c: $c, shown: $shown)
        }
        if let i = c.styles.firstIndex(where: { $0.name == shown }) {
            Card(title: "Tone") { Pick("How should it sound?", c.styles[i].feel.about, Binding { c.styles[i].feel } set: { c.styles[i].tone = $0 }) }
            VStack(alignment: .leading, spacing: 10) {
                Text("Short forms").font(brand(16, .semibold)).findable("Short forms")
                ShorthandPicker(style: $c.styles[i])
            }
        }
        Card { Switch("Learn from my corrections", "Fix something iMutter typed, like “because” to “bc” or a capital letter, and it does it your way from then on.", on: $c.learnsStyle) }
        Card(title: "Which style where") {
            ForEach(c.styleForApp.keys.sorted(), id: \.self) { id in
                Row(title: Apps.name(id)) {
                    HStack {
                        Segments(title: Apps.name(id), value: Binding { c.styleForApp[id] ?? c.otherStyle } set: { c.styleForApp[id] = $0 }, options: c.styles.map { ($0.name, $0.name) }, fills: false).fixedSize()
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
    @State private var heard = ""
    @State private var meant = ""
    @State private var listening: UUID?
    var body: some View {
        BannerText(examples: [Example(said: "ask zeez if I mutter is open", got: "Ask Aziz if iMutter is open.", mark: "Aziz")])
        Card(title: "Always spell these right") {
            ForEach(c.words) { word in
                Row(title: word.word, about: listening == word.id ? "Listening. Say it once…" : word.heardAs.isEmpty ? "Say it so iMutter knows how it sounds to the speech model." : "Also heard as " + word.heardAs.map { "“\($0)”" }.joined(separator: ", ")) {
                    HStack {
                        Button("Say it") { say(word) }.disabled(listening != nil)
                        Button("Remove", systemImage: "minus.circle") { c.words.removeAll { $0.id == word.id } }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
            HStack { TextField("Add a name or word", text: $new).textFieldStyle(PlainField()).onSubmit(add); Button("Add", action: add).disabled(new.trimmingCharacters(in: .whitespaces).isEmpty) }.padding(.horizontal, 15).padding(.vertical, 10)
        }
        Card(title: "Phrases to remember") {
            ForEach(c.phrases) { one in
                Row(title: "“\(one.heard)”", about: "Becomes “\(one.meant)”") { Button("Remove", systemImage: "minus.circle") { c.phrases.removeAll { $0.id == one.id } }.labelStyle(.iconOnly).buttonStyle(.borderless) }
            }
            HStack {
                TextField("When it hears", text: $heard).textFieldStyle(PlainField())
                TextField("Type this", text: $meant).textFieldStyle(PlainField()).onSubmit(addPhrase)
                Button("Add", action: addPhrase).disabled([heard, meant].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            }.padding(.horizontal, 15).padding(.vertical, 10)
            if c.phrases.isEmpty { Text("Or choose “That was wrong” in the menu bar, fix the words, and iMutter adds them here.").font(.system(size: 12.5)).foregroundStyle(faint).padding(.horizontal, 16).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading) }
        }
        Card(title: "Learning") {
            Switch("Learn from my fixes", "If you correct a name by hand, iMutter remembers it.", on: $c.learnsFromFixes)
        }
    }

    private func addPhrase() {
        let one = KnownPhrase(heard: heard.trimmingCharacters(in: .whitespaces), meant: meant.trimmingCharacters(in: .whitespaces))
        guard !one.heard.isEmpty, !one.meant.isEmpty, one.heard != one.meant else { return }
        Phrases.add(one, to: &c.phrases)
        (heard, meant) = ("", "")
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
    /// The person's own snippets, or one to show the idea.
    private var shown: [Example] {
        let mine = c.snippets.filter { !$0.say.isEmpty && !$0.get.isEmpty }.prefix(4).map { Example(said: $0.say, got: $0.get) }
        return mine.isEmpty ? [Example(said: "running late", got: "Running late, be there in [minutes]!")] : Array(mine)
    }
    var body: some View {
        BannerText(examples: shown, follows: false).id(shown.map(\.got))
        Card(title: "Say this, get that") {
            ForEach($c.snippets) { $s in
                HStack {
                    TextField("When I say", text: $s.say).frame(width: 150)
                    Image(systemName: "arrow.right").foregroundStyle(faint)
                    TextField("Type this", text: $s.get, axis: .vertical)
                    Button("Remove", systemImage: "minus.circle") { c.snippets.removeAll { $0.id == s.id } }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }.textFieldStyle(PlainField()).padding(.horizontal, 15).padding(.vertical, 8)
            }
            Row(title: "New snippet") { Button("Add") { c.snippets.append(Snippet(say: "", get: "")) } }
        }
        Text("Put blanks in [brackets]. The first one is selected after typing, so you can fill it in.").font(.system(size: 12.5)).foregroundStyle(faint).padding(.horizontal, 4)
    }
}

private struct BubblePage: View {
    @Binding var c: Choices
    @State private var shown = 1
    var body: some View {
        Banner(height: 264) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Segments(title: "Preview", value: $shown, options: [(0, "Listening"), (1, "Your words"), (2, "Error")], fills: false).fixedSize().padding(.bottom, 16)
            }.frame(maxWidth: .infinity).background { EdgeCard(side: c.side, isError: shown == 2, size: c.bubbleSize, text: shown == 1 ? "See you Thursday. Bring the blue folder!" : shown == 2 ? "The microphone didn’t start." : "", top: c.side == .top ? 0 : 24, level: { let n = CACurrentMediaTime(); return 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3) }) }
        }
        Card(title: "Look") {
            Switch("Show it while I talk", "Problems and questions always show.", on: $c.showsBubble)
            Pick("Where", "Which side of the screen it comes out of.", $c.side)
            SizeRow(c: $c)
            Switch("Changed words shimmer", "In apps that say where their text is.", on: $c.shimmer)
        }.onAppear { if SettingsWindow.shared.isOpen { Overlay.shared.isPreviewing = true } }.onDisappear { Overlay.shared.isPreviewing = false }
    }
}

private struct ModelsPage: View {
    @Binding var c: Choices
    @State private var d = Downloads.shared
    @State private var loaded = false
    @State private var used = 0
    var body: some View {
        Banner(height: 172) {
            MemoryStage(used: used, isLoaded: loaded, canLoad: d.language == .ready) {
                Task { if loaded { await LanguageModel.shared.unload() } else { try? await LanguageModel.shared.load() }; loaded = await LanguageModel.shared.isLoaded; used = await LanguageModel.shared.memory() + LanguageModel.footprint(getpid()) }
            }
        }
        Card(title: "On this Mac") {
            Row(title: "Listening", about: "Parakeet by NVIDIA, about 465 MB.") { DownloadStatus(status: d.speech, get: d.getSpeech, cancel: d.cancelSpeech) { remove("Remove Parakeet?", "iMutter can’t hear you without it.", d.removeSpeech) } }
            Row(title: "Understanding", about: "Gemma 4 by Google, 5.2 GB.") { DownloadStatus(status: d.language, get: d.getLanguage, cancel: d.cancelLanguage) { remove("Remove Gemma?", "iMutter still types, but it can’t clean up what you say as well.", d.removeLanguage) } }
            if Links.shared.hasHelper { Row(title: "Video links", about: "yt-dlp, a free program that gets the sound from YouTube, Vimeo and other sites.") { if Links.shared.ownsHelper { Button("Remove") { Links.shared.removeHelper() } } else { Text("Already on your Mac").foregroundStyle(faint) } } }
            if d.speech == .ready || d.language == .ready || d.voice == .ready { Row(title: "Remove all models", about: "\(Uninstall.size.map { "Frees \($0). " } ?? "")Your settings and words stay.") { Button("Remove…") { remove("Remove all models?", "iMutter can’t hear you without them.", d.removeAll) } } }
        }
        Card(title: "Memory") {
            Pick("Unload when idle", "Frees about 3 GB. The next use takes a moment longer.", $c.unloadMinutes, unloadTimes)
            Switch("Unload on low battery", on: $c.unloadsOnLowBattery)
        }.task { while !Task.isCancelled { loaded = await LanguageModel.shared.isLoaded; used = await LanguageModel.shared.memory() + LanguageModel.footprint(getpid()); try? await Task.sleep(for: .seconds(2)) } }
    }
}

@MainActor private func remove(_ title: String, _ about: String, _ job: @escaping @MainActor () async -> Void) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = about + " You can download \(title.contains("all") ? "them" : "it") again whenever you want."
    alert.addButton(withTitle: "Remove").hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
    alert.buttons[0].keyEquivalent = ""
    if alert.runModal() == .alertFirstButtonReturn { Task { await job() } }
}

private struct PrivacyPage: View {
    @Binding var c: Choices
    @State private var tick = 0
    var body: some View {
        Banner(height: 178) { QuoteShow(examples: Scenes.privacy, type: 38) }
        Label("What you say stays on this Mac. The internet is only used to download models, check for updates, get a link you want transcribed, and open searches and websites you ask for.", systemImage: "lock.fill").font(.system(size: 13)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
        Card(title: "Your words") {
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
            Row(title: "Microphone", about: "To hear you.") { if MicrophoneAccess.isAllowed { Text("Allowed").foregroundStyle(faint) } else { Button("Allow") { SetupWindow.shared.show(onlyMissing: true) } } }
            Row(title: "Accessibility", about: "To notice your talk keys and type for you.") { if AX.isAllowed { Text("Allowed").foregroundStyle(faint) } else { Button("Allow") { SetupWindow.shared.show(onlyMissing: true) } } }
            Row(title: "Reminders", about: "To add what you ask it to remind you about. Without it, iMutter reminds you itself.") {
                if Reminders.isAsked { Text(Reminders.isOn ? "Allowed" : "Off").foregroundStyle(faint) } else { Text("Asks the first time").foregroundStyle(faint) }
            }
        }.id(tick).task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); tick += 1 } }
    }
}

private struct PluginsPage: View {
    @Binding var c: Choices
    @State private var all = Plugin.all()
    var body: some View {
        if all.isEmpty {
            VStack(spacing: 7) {
                Image(systemName: "puzzlepiece.extension").font(.system(size: 30, weight: .light)).foregroundStyle(mark).padding(.bottom, 4)
                Text("No plugins yet").font(.system(size: 16, weight: .semibold))
                Text("Drop a plugin into the folder and it shows up here.").font(.system(size: 13)).foregroundStyle(faint)
            }.frame(maxWidth: .infinity).padding(.vertical, 34)
        }
        Card(title: all.isEmpty ? "" : "Installed") {
            ForEach(all) { p in Switch(p.info.name, p.info.about ?? "", on: Binding { c.pluginsOn.contains(p.id) } set: { on in c.pluginsOn.removeAll { $0 == p.id }; if on { c.pluginsOn.append(p.id) } }) }
            Row(title: "Plugins folder", about: "Each plugin is a folder with a script that changes your finished text. Only turn on ones you trust: they can do anything a program can.") {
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
        let words = t.wordCounts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(5)
        Banner(height: 178) {
            VStack(spacing: 3) {
                Text(t.words, format: .number).font(brand(70)).tracking(-2).monospacedDigit().contentTransition(.numericText())
                Text(t.words == 0 ? "words so far. Hold \(Settings.shared.choices.talkKey.words) and say something." : t.words == 1 ? "word spoken instead of typed" : "words spoken instead of typed").font(.system(size: 15, weight: .medium))
            }.foregroundStyle(deep).accessibilityElement(children: .combine)
        }
        LazyVGrid(columns: Array(repeating: .init(.flexible(), spacing: 10), count: 3), spacing: 10) {
            tile("Time saved", Duration.seconds(saved).formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
            tile("Words a minute", t.seconds > 5 ? "\(Int(Double(t.words) / t.seconds * 60))" : "–")
            tile("Minds changed", t.corrections.formatted())
            tile("Top emoji", t.emoji.max { $0.value < $1.value }?.key ?? "–")
            tile("Top letter", t.letters.max { $0.value < $1.value }?.key.uppercased() ?? "–")
            tile("Times you talked", t.dictations.formatted())
        }
        if let most = words.first?.value {
            VStack(alignment: .leading, spacing: 12) {
                Text("Words you say most").font(brand(16, .semibold))
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 9) {
                    ForEach(Array(words), id: \.key) { word, count in
                        GridRow {
                            Text(word).lineLimit(1)
                            GeometryReader { g in Capsule().fill(accent).frame(width: max(8, g.size.width * Double(count) / Double(most))) }.frame(height: 8)
                            Text(count, format: .number).monospacedDigit().foregroundStyle(faint).gridColumnAlignment(.trailing)
                        }.accessibilityElement(children: .combine)
                    }
                }
            }
        }
        HStack { Text("Time saved is compared with typing 40 words a minute.").font(.system(size: 12.5)).foregroundStyle(faint); Spacer(); Button("Reset stats") { withAnimation { h.clearStats() } }.disabled(t.words == 0) }.padding(.horizontal, 4)
    }
    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(brand(27, .semibold)).tracking(-0.5).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(ink)
            Text(title).font(.system(size: 12.5)).foregroundStyle(faint)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 15).padding(.vertical, 13).background(panel, in: .rect(cornerRadius: 15)).accessibilityElement(children: .combine)
    }
}

private struct AboutPage: View {
    @State private var u = Updates.shared
    @Bindable private var settings = Settings.shared
    var body: some View {
        Banner(height: 250) {
            VStack(spacing: 0) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
                Text("iMutter").font(brand(34)).tracking(-0.9).padding(.top, 6)
                Text("You mutter, it gets typed!").font(.system(size: 15, weight: .medium)).padding(.top, 1)
                Text("Version \(Updates.version)").font(.system(size: 12.5)).opacity(0.8).padding(.top, 8)
            }.foregroundStyle(deep)
        }
        Card {
            Row(title: "Updates", about: u.message.isEmpty ? "From GitHub." : u.message) { HStack {
                if u.found != nil { Button(u.failed ? "Open GitHub" : "Update") { u.failed ? u.openPage() : u.install() }.disabled(u.isBusy) }
                if u.found == nil || u.failed { Button(u.failed ? "Try again" : "Check for updates") { u.failed ? u.install() : u.check() }.disabled(u.isBusy) }
            } }
            Switch("Check by itself", "When iMutter opens, and every day at 12. It tells you if there’s a new version.", on: $settings.choices.checksDaily)
            Row(title: "Made by") { Link("Jonah Feinberg", destination: URL(string: "https://jonahfeinberg.com")!).foregroundStyle(accentText).pointerStyle(.link) }
            Row(title: "Contact") { Text(verbatim: "jonah@jonahfeinberg.com").foregroundStyle(ink).textSelection(.enabled) }
            Row(title: "License", about: "Free and open source.") { Text("MIT") }
        }
    }
}

// MARK: Pictures for the pages

/// The talk keys, being pressed the ways that work.
private struct KeyStage: View {
    let keys: Shortcut
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var start = Date()
    /// What to say, and when the keys are down, in seconds.
    private static let ways: [(String, [ClosedRange<Double>])] = [("Hold to talk, let go to finish", [0.5...2.7]), ("Tap twice to go hands-free", [0.5...0.68, 0.92...1.1])]
    var body: some View {
        TimelineView(.periodic(from: start, by: 1 / 30)) { time in
            let t = max(0, time.date.timeIntervalSince(start)), way = Self.ways[Int(t / 3.4) % 2], now = t.truncatingRemainder(dividingBy: 3.4)
            let isDown = !calm && way.1.contains { $0.contains(now) }
            VStack(spacing: 18) {
                HStack(spacing: 10) { ForEach(keys.labels, id: \.self) { Keycap(label: $0.lowercased(), wide: $0 == "Space", isDown: isDown) } }.animation(.easeOut(duration: 0.12), value: isDown)
                Text(calm ? "Hold to talk, or tap twice to go hands-free" : way.0).font(.system(size: 15, weight: .medium)).foregroundStyle(deep).contentTransition(.opacity).animation(.easeOut(duration: 0.25), value: way.0)
            }
        }.accessibilityElement().accessibilityLabel("Hold \(keys.words) to talk, or tap twice to go hands-free. Escape cancels.")
    }
}

/// How much memory iMutter is using, next to what this Mac has.
private struct MemoryStage: View {
    let used: Int, isLoaded: Bool, canLoad: Bool
    let change: () -> Void
    @State private var isBusy = false
    var body: some View {
        let all = Double(ProcessInfo.processInfo.physicalMemory) / Double(1 << 30), now = Double(used) / 1e9
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(now.formatted(.number.precision(.fractionLength(1)))) GB").font(brand(48)).tracking(-1.4).monospacedDigit().contentTransition(.numericText())
                    Text(isLoaded ? "of memory in use. Ready to go." : "of memory in use. Gemma loads when you talk.").font(.system(size: 14, weight: .medium))
                }
                Spacer()
                Button { isBusy = true; change() } label: { Text(isBusy ? "One moment…" : isLoaded ? "Free it now" : "Load now").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(leaf).padding(.horizontal, 15).frame(height: 32).background(deep, in: .capsule).contentShape(.capsule) }.buttonStyle(.plain).disabled(!canLoad || isBusy)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(deep.opacity(0.12))
                    Capsule().fill(accent).frame(width: max(10, g.size.width * min(now / all, 1)))
                }
            }.frame(height: 10).accessibilityHidden(true)
            Text("This Mac has \(Int(all.rounded())) GB").font(.system(size: 12.5, weight: .medium)).frame(maxWidth: .infinity, alignment: .trailing)
        }.foregroundStyle(deep).padding(.horizontal, 26)
            .animation(.spring(duration: 0.6, bounce: 0.1), value: used).onChange(of: isLoaded) { isBusy = false }
            .task(id: isBusy) { if isBusy { try? await Task.sleep(for: .seconds(20)); isBusy = false } }
    }
}

/// Little windows to pick white, dark or automatic from.
private struct LookPicker: View {
    @Binding var look: Choices.Look
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Appearance").font(brand(16, .semibold)).padding(.leading, 2).findable("Appearance")
            HStack(spacing: 12) { ForEach(Choices.Look.allCases, id: \.self) { tile($0) } }
        }
    }
    private func tile(_ l: Choices.Look) -> some View {
        let isOn = look == l
        return Button { look = l; Look.update() } label: {
            VStack(spacing: 8) {
                ZStack {
                    if l != .dark { page(dark: false) }
                    if l == .dark { page(dark: true) }
                    if l == .system { page(dark: true).mask(alignment: .trailing) { GeometryReader { g in Rectangle().frame(width: g.size.width / 2).offset(x: g.size.width / 2) } } }
                }.frame(height: 88).clipShape(.rect(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(isOn ? ink : line, lineWidth: isOn ? 2.5 : 1))
                Text(l.rawValue).font(.system(size: 13, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? mark : faint)
            }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel("Appearance: \(l.rawValue)").accessibilityAddTraits(isOn ? .isSelected : [])
    }
    private func page(dark: Bool) -> some View {
        let text = dark ? Color.white.opacity(0.26) : Color.black.opacity(0.13), page = dark ? Color(white: 0.17) : .white
        return HStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Color.black
                EdgeShape(side: .right, wide: 40, tall: 12, top: 14).fill(page)
                VStack(alignment: .leading, spacing: 8) { ForEach(0..<5) { i in Capsule().fill(i == 0 ? (dark ? Color.white : .black) : .white.opacity(0.45)).frame(width: 24, height: 4) } }.padding(.top, 18).padding(.trailing, 9)
            }.frame(width: 46).clipped()
            VStack(alignment: .leading, spacing: 7) { RoundedRectangle(cornerRadius: 5).fill(text.opacity(0.5)).frame(height: 28); Capsule().fill(text).frame(height: 5); Capsule().fill(text).frame(width: 52, height: 5); Spacer(minLength: 0) }.padding(9).background(page)
        }.overlay(alignment: .leading) { Color.clear }
    }
}
