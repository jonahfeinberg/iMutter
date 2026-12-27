import Foundation
import Observation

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
    enum Sounds: String, Codable, CaseIterable { case glass = "Glass", bubbly = "Bubbly", felt = "Felt", tap = "Tap", off = "Off" }
    enum When: String, Codable, CaseIterable { case codeApps = "In code apps", always = "Always", never = "Never" }
    enum History: String, Codable, CaseIterable { case off = "Off", day = "For 1 day", week = "For 1 week", forever = "Forever" }
    enum Look: String, Codable, CaseIterable { case light = "White", dark = "Dark", system = "Match my Mac" }

    /// Goes up when a saved setting changes meaning.
    var version = 2
    var didSetup = false
    var microphone = ""  // empty: the Mac's current input
    var pausesMusic = true
    var sounds = Sounds.glass
    /// Volume for each sound, 0 to 1.
    var volumes: [String: Double] = [:]
    func volume(_ s: Sounds) -> Double { volumes[s.rawValue] ?? 0.7 }
    var look = Look.light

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
    var styleForApp: [String: String] = ["com.apple.MobileSMS": "Texting", "com.hnc.Discord": "Texting", "net.whatsapp.WhatsApp": "Texting", "com.apple.mail": "Email"]
    var otherStyle = "Everything else"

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
        // Settings added in later versions keep their defaults, and one that can't be read doesn't take the others with it.
        func read(_ all: [String: Any]) -> Choices? { try? JSONDecoder().decode(Choices.self, from: JSONSerialization.data(withJSONObject: all)) }
        var merged = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Choices()))) as? [String: Any] ?? [:]
        if let data = UserDefaults.standard.data(forKey: Self.key), var saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            // Version 1 had other styles, sounds and colors.
            if saved["version"] == nil { for old in ["styles", "styleForApp", "otherStyle", "sounds", "look", "didSetup"] { saved[old] = nil } }
            for (name, value) in saved where merged[name] != nil {
                let before = merged[name]
                merged[name] = value
                if read(merged) == nil { merged[name] = before }
            }
        }
        choices = read(merged) ?? Choices()
    }

    private func save() { if let data = try? JSONEncoder().encode(choices) { UserDefaults.standard.set(data, forKey: Self.key) } }
}
