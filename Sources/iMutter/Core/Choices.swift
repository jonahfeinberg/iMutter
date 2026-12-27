import Foundation
import Observation

/// How one kind of message is written. Only capitals and punctuation change, never words.
struct WritingStyle: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var example: String
    var capitals: Bool { example.first(where: \.isLetter)?.isUppercase ?? true }
    var lastPeriod: Bool { example.trimmingCharacters(in: .whitespaces).last.map { ".!?".contains($0) } ?? true }
    var apostrophes: Bool { !Phrase.matches(#"\b(im|dont|cant|wont|thats|its a|didnt|ill be|youre)\b"#, example) }
    var commas: Bool { Phrase.words(example).count < 6 || example.contains(",") }

    static let friends = WritingStyle(name: "Friends", example: "yeah im down, what time")
    static let email = WritingStyle(name: "Email", example: "Yes, that works for me. What time?")
    static let work = WritingStyle(name: "School and work", example: "That works. What time should I arrive?")
}

struct KnownWord: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var word: String
    /// What the speech model writes instead.
    var heardAs: [String] = []
    var learned = false
}

struct Snippet: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var say: String
    var get: String
}

struct Choices: Codable, Equatable {
    enum Corner: String, Codable, CaseIterable { case bottomRight = "Bottom right", bottomLeft = "Bottom left", topRight = "Top right", topLeft = "Top left", typing = "Where I’m typing" }
    enum Size: String, Codable, CaseIterable { case small = "Small", medium = "Medium", large = "Large" }
    enum Bend: String, Codable, CaseIterable { case bubbly = "Bubbly", gentle = "Gentle" }
    enum Sounds: String, Codable, CaseIterable { case soft = "Soft", bubbly = "Bubbly", off = "Off" }
    enum When: String, Codable, CaseIterable { case codeApps = "In code apps", always = "Always", never = "Never" }
    enum History: String, Codable, CaseIterable { case off = "Off", day = "For 1 day", week = "For 1 week", forever = "Forever" }
    enum Look: String, Codable, CaseIterable { case system = "Match my Mac", light = "Light", dark = "Dark" }

    var didSetup = false
    var microphone = ""  // empty: the Mac's current input
    var pausesMusic = true
    var sounds = Sounds.soft
    var look = Look.system

    var fixesCorrections = true
    var voiceEdits = true
    var thinkOutLoud = false
    var literal = false
    var whisper = true
    var onlyMyVoice = false
    var sendIt = false
    var sendItEverywhere = true
    var sendItApps: [String] = []

    var fillers = CleanRules.Fillers.remove
    var finalCheck = true
    var lists = true
    var emoji = true
    var math = true
    var dates = true
    var code = When.codeApps

    var styles = [WritingStyle.friends, .email, .work]
    var styleForApp: [String: String] = ["com.apple.MobileSMS": "Friends", "com.hnc.Discord": "Friends", "com.apple.mail": "Email"]
    var otherStyle = "School and work"

    var words: [KnownWord] = [KnownWord(word: "iMutter", heardAs: ["I mutter", "eye mutter"])]
    var learnsFromFixes = true
    var usesNearbyText = true
    var snippets = [Snippet(say: "shrug", get: "¯\\_(ツ)_/¯"), Snippet(say: "running late", get: "Running late, be there in [minutes]!")]

    var showsBubble = true
    var corner = Corner.bottomRight
    var size = Size.medium
    var bend = Bend.bubbly
    var shimmer = true

    var unloadMinutes = 10  // 0: never
    var unloadsOnLowBattery = true
    var history = History.day
    var skipsPasswords = true
    var pluginsOn: [String] = []
    var allowsShortcuts = false
}

/// The person's settings, saved as they change.
@MainActor @Observable
final class Settings {
    static let shared = Settings()
    private static let key = "choices"
    var choices: Choices { didSet { if choices != oldValue { save() } } }

    private init() {
        // Settings added in later versions keep their defaults.
        let encoder = JSONEncoder()
        var merged = (try? JSONSerialization.jsonObject(with: encoder.encode(Choices()))) as? [String: Any] ?? [:]
        if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            merged.merge(saved) { $1 }
        }
        choices = (try? JSONDecoder().decode(Choices.self, from: JSONSerialization.data(withJSONObject: merged))) ?? Choices()
    }

    private func save() { if let data = try? JSONEncoder().encode(choices) { UserDefaults.standard.set(data, forKey: Self.key) } }
}
