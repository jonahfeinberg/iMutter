import AppKit
import Foundation
import Observation

struct Dictated: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var app = ""
    var raw = ""
    var text = ""
    var seconds = 0.0
}

/// Recent dictations and the numbers on the Stats page. The words themselves are only kept as long as the person chose.
@MainActor @Observable
final class History {
    static let shared = History()
    struct Totals: Codable { var words = 0, seconds = 0.0, dictations = 0, corrections = 0; var wordCounts: [String: Int] = [:], letters: [String: Int] = [:], emoji: [String: Int] = [:] }

    private(set) var recent: [Dictated] = []
    private(set) var totals: Totals
    private static let common: Set<String> = Set("the a an and or but to of in on at is it i you he she we they that this for with was are be have has had do did not my your so if as me its im just can will what there then than from up out about when get go".split(separator: " ").map(String.init))

    private init() {
        totals = UserDefaults.standard.data(forKey: "totals").flatMap { try? JSONDecoder().decode(Totals.self, from: $0) } ?? Totals()
        recent = (try? Data(contentsOf: Paths.history)).flatMap { try? JSONDecoder().decode([Dictated].self, from: $0) } ?? []
        // Made-up numbers, for pictures of the Stats page.
        if ProcessInfo.processInfo.environment["IMUTTER_STATS"] != nil { totals = Totals(words: 12_480, seconds: 5_310, dictations: 214, corrections: 37, wordCounts: ["thursday": 48, "awesome": 41, "practice": 29, "tomorrow": 22, "pizza": 13], letters: ["e": 900], emoji: ["🔥": 12]) }
        // Words left over from a crash.
        if let lost = try? String(contentsOf: Paths.unfinished, encoding: .utf8), !lost.isEmpty { recent.insert(Dictated(app: "Recovered", raw: lost, text: lost), at: 0) }
        try? FileManager.default.removeItem(at: Paths.unfinished)
        tidy()
    }

    func add(_ item: Dictated, corrections: Int) {
        recent.insert(item, at: 0)
        totals.dictations += 1
        totals.seconds += item.seconds
        totals.corrections += corrections
        for word in Phrase.words(item.text) {
            let bare = Phrase.bare(word)
            if !bare.isEmpty { totals.words += 1; if bare.count > 2, !Self.common.contains(bare) { totals.wordCounts[bare, default: 0] += 1 } }
        }
        for c in item.text.lowercased() {
            if c.isLetter, c.isASCII { totals.letters[String(c), default: 0] += 1 }
            if c.unicodeScalars.first!.properties.isEmojiPresentation || (c.unicodeScalars.count > 1 && c.unicodeScalars.first!.properties.isEmoji) { totals.emoji[String(c), default: 0] += 1 }
        }
        if totals.wordCounts.count > 4000 { totals.wordCounts = totals.wordCounts.filter { $0.value > 1 } }
        UserDefaults.standard.set(try? JSONEncoder().encode(totals), forKey: "totals")
        tidy()
    }

    /// Words that were taken away again. They can be copied from Recent, but don't count for the stats.
    func keep(_ text: String, app: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, recent.first?.text != text else { return }
        recent.insert(Dictated(app: app, raw: text, text: text), at: 0)
        tidy()
    }

    func tidy() {
        let keep = Settings.shared.choices.history
        let limit: TimeInterval = switch keep { case .off: 0; case .month: 31 * 86400; case .year: 366 * 86400; case .forever: .infinity }
        // With history off, the last one stays in memory so it can still be copied, but is never saved.
        recent = keep == .off ? Array(recent.prefix(1)) : Array(recent.filter { Date().timeIntervalSince($0.date) < limit }.prefix(5000))
        if keep == .off { try? FileManager.default.removeItem(at: Paths.history) } else if let data = try? JSONEncoder().encode(recent) {
            try? data.write(to: Paths.history, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.history.path)
        }
    }

    func clear() { recent = []; try? FileManager.default.removeItem(at: Paths.history) }
    func clearStats() { totals = Totals(); UserDefaults.standard.removeObject(forKey: "totals") }

    /// Saves a mistake to a plain file. Nothing is ever sent.
    func report(_ item: Dictated, wanted: String) {
        let entry = "Date: \(item.date.formatted())\nHeard: \(item.raw)\nWrote: \(item.text)\nWanted: \(wanted)\n\n"
        if let handle = try? FileHandle(forWritingTo: Paths.mistakes) { handle.seekToEndOfFile(); handle.write(Data(entry.utf8)); try? handle.close() } else { try? entry.write(to: Paths.mistakes, atomically: true, encoding: .utf8) }
    }

    static func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}
