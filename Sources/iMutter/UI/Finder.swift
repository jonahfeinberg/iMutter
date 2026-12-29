import SwiftUI

/// Finds settings by what they're called, or by what people would call them.
enum Finder {
    struct Item: Identifiable, Hashable {
        let page: SettingsWindow.Page, title: String
        /// Other words for it.
        var also = ""
        var id: String { page.rawValue + title }
    }

    /// The titles are the same as on the pages, so the right one can light up. Tests check that.
    static let all: [Item] = [
        .init(page: .general, title: "Talk", also: "keys shortcut hotkey keyboard fn globe hold press hands-free"), .init(page: .general, title: "Literal", also: "keys shortcut hotkey exact words"),
        .init(page: .general, title: "Appearance", also: "dark mode light white theme color look"), .init(page: .general, title: "Open at login", also: "start startup launch automatically"), .init(page: .general, title: "Microphone", also: "input mic airpods headset"),
        .init(page: .general, title: "Setup guide", also: "tutorial intro replay help tour"), .init(page: .general, title: "Uninstall iMutter", also: "delete remove app"),
        .init(page: .talking, title: "Fix “wait, I meant…” as I go", also: "corrections mistakes change mind"), .init(page: .talking, title: "Voice edits", also: "scratch that change replace selected text editing"), .init(page: .talking, title: "When to type", also: "live pause wait sure speed timing"),
        .init(page: .talking, title: "Literal mode", also: "exact words no cleanup"), .init(page: .talking, title: "Only listen to me", also: "other people voices background noise my voice"), .init(page: .talking, title: "Teach my voice", also: "sample train recognize speaker"),
        .init(page: .talking, title: "“Send it” sends it", also: "enter return message submit"), .init(page: .talking, title: "“Enter” and “press enter” do too", also: "return send"),
        .init(page: .assistant, title: "Assistant", also: "commands voice orders actions timers reminders search math click"), .init(page: .assistant, title: "Your commands", also: "custom own shortcuts phrases automation"), .init(page: .assistant, title: "Things to say", also: "help examples what can it do list"),
        .init(page: .transcribe, title: "Transcribe a file or link", also: "video audio youtube recording mp3 podcast subtitles transcript"),
        .init(page: .cleanup, title: "Filler words", also: "um uh like remove"), .init(page: .cleanup, title: "Make paragraphs", also: "line breaks spacing long"), .init(page: .cleanup, title: "Understand what’s on screen", also: "context names nearby app website"),
        .init(page: .style, title: "Writing style", also: "tone texting email formal casual lowercase capitals punctuation"), .init(page: .style, title: "How should it sound?", also: "tone formal casual neat"), .init(page: .style, title: "Short forms", also: "abbreviations slang idk bc texting"), .init(page: .style, title: "Learn from my corrections", also: "fixes adapt style"), .init(page: .style, title: "Everything else", also: "which style where apps default"),
        .init(page: .words, title: "Always spell these right", also: "names dictionary vocabulary spelling words add"), .init(page: .words, title: "Phrases to remember", also: "that was wrong misheard replace instead always"), .init(page: .words, title: "Learn from my fixes", also: "names corrections remember"),
        .init(page: .snippets, title: "Say this, get that", also: "snippets text expansion templates shortcuts"),
        .init(page: .bubble, title: "Show it while I talk", also: "black shape bubble overlay hide"), .init(page: .bubble, title: "Where", also: "side position left right top edge shape"), .init(page: .bubble, title: "Size", also: "bigger smaller shape"), .init(page: .bubble, title: "Changed words shimmer", also: "glint animation highlight"),
        .init(page: .sounds, title: "Sounds", also: "chime start stop volume silent beep"), .init(page: .sounds, title: "Mute my Mac while I talk", also: "audio sound quiet silence video volume"), .init(page: .sounds, title: "Pause music too", also: "spotify apple music song"),
        .init(page: .models, title: "Listening", also: "speech model parakeet download"), .init(page: .models, title: "Understanding", also: "language model gemma download ai"), .init(page: .models, title: "Video links", also: "yt-dlp youtube helper"), .init(page: .models, title: "Remove all models", also: "delete uninstall free space disk storage"), .init(page: .models, title: "Unload when idle", also: "memory ram free gb slow"), .init(page: .models, title: "Unload on low battery", also: "power memory"),
        .init(page: .privacy, title: "Keep history", also: "recent save words delete"), .init(page: .privacy, title: "Clear history", also: "delete recent remove"), .init(page: .privacy, title: "Turn off in password fields", also: "secure passwords"), .init(page: .privacy, title: "Mistake file", also: "report wrong bug email feedback"), .init(page: .privacy, title: "Accessibility", also: "permission allow access"), .init(page: .privacy, title: "Reminders", also: "permission allow"),
        .init(page: .plugins, title: "Plugins folder", also: "scripts extensions add-ons"), .init(page: .plugins, title: "Let Shortcuts start iMutter", also: "automation url siri"),
        .init(page: .stats, title: "Stats", also: "words a minute time saved numbers most used reset"),
        .init(page: .about, title: "Updates", also: "new version check upgrade github"), .init(page: .about, title: "Check by itself", also: "updates automatic daily launch new version"), .init(page: .about, title: "Contact", also: "email help support feedback jonah"), .init(page: .about, title: "License", also: "open source mit github"),
    ]

    private static func words(_ s: String) -> [String] { s.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// The best ones first. Every word has to fit somewhere, but it doesn't have to be finished or spelled quite right.
    static func find(_ typed: String) -> [Item] {
        let small: Set<String> = ["the", "a", "my", "i", "to", "how", "do", "setting", "settings", "turn", "on", "off", "is", "where"], all = words(typed), kept = all.filter { !small.contains($0) }, want = kept.isEmpty ? all : kept
        guard !want.isEmpty else { return [] }
        func fit(_ word: String, _ list: [String]) -> Int {
            if list.contains(word) { return 3 }
            if list.contains(where: { $0.hasPrefix(word) }) { return 2 }
            return word.count > 4 && list.contains { $0.count > 3 && Phrase.distance($0, word) <= 1 || $0.count > 3 && word.hasPrefix($0) } ? 1 : 0
        }
        let scored: [(Item, Int)] = Self.all.compactMap { item in
            let title = words(item.title), also = words(item.also), page = words(item.page.rawValue)
            var sum = 0
            for word in want {
                let best = max(fit(word, title) * 4, fit(word, also) * 2, fit(word, page))
                if best == 0 { return nil }
                sum += best
            }
            return (item, sum)
        }
        return scored.enumerated().sorted { ($0.element.1, $1.offset) > ($1.element.1, $0.offset) }.map(\.element.0)
    }
}

/// What the search found, each a click away.
struct FoundList: View {
    let found: [Finder.Item], open: (Finder.Item) -> Void
    var body: some View {
        if found.isEmpty {
            VStack(alignment: .leading, spacing: 4) { Text("Nothing with that name").font(.system(size: 15, weight: .medium)); Text("Try another word, like “sound” or “keys”.").foregroundStyle(faint) }
        } else { Card { ForEach(found.prefix(12)) { FoundRow(item: $0, open: open) } } }
    }
}

private struct FoundRow: View {
    let item: Finder.Item, open: (Finder.Item) -> Void
    @State private var hovers = false
    var body: some View {
        Button { open(item) } label: {
            HStack(spacing: 13) {
                Image(systemName: item.page.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(mark).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) { Text(item.title).foregroundStyle(ink); if item.title != item.page.rawValue { Text(item.page.rawValue).font(.system(size: 12.5)).foregroundStyle(faint) } }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(faint)
            }.padding(.horizontal, 16).frame(minHeight: 50).background(hovers ? ink.opacity(0.035) : .clear, in: .rect(cornerRadius: 14)).contentShape(.rect)
        }.buttonStyle(.plain).onHover { hovers = $0 }
    }
}

extension EnvironmentValues { @Entry var foundSetting = "" }

/// Lights up when the search leads here.
private struct Findable: ViewModifier {
    let title: String
    @Environment(\.foundSetting) private var found
    func body(content: Content) -> some View { content.background(found == title ? accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 14)).id("setting " + title) }
}
extension View { func findable(_ title: String) -> some View { modifier(Findable(title: title)) } }
