import Foundation
import Observation

struct KnownWord: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var word: String
    /// What the speech model writes instead.
    var heardAs: [String] = []
    var learned = false
}

/// What was heard wrong, and what it should have been. From "That was wrong", or added by hand.
struct KnownPhrase: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var heard: String
    var meant: String
}

struct Snippet: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var say: String
    var get: String
}

struct Choices: Codable, Equatable {
    /// Where the black shape grows from.
    enum Side: String, Codable, CaseIterable { case right = "Right", left = "Left", top = "Top" }
    enum Sounds: String, Codable, CaseIterable {
        case murmur = "Murmur", pillow = "Pillow", moon = "Moon", cloud = "Cloud", cotton = "Cotton", dew = "Dew", hush = "Hush", feather = "Feather", bubble = "Bubble", droplet = "Droplet", pop = "Pop", marble = "Marble", felt = "Felt piano", kalimba = "Kalimba", breath = "Breath", halo = "Halo", wood = "Wood", velvet = "Velvet", latch = "Latch", harp = "Harp", off = "Off"
        static let soft: [Sounds] = [.murmur, .pillow, .moon, .cloud, .cotton, .dew, .hush, .feather]
        static let bright = allCases.filter { !soft.contains($0) && $0 != .off }
        var about: String {
            switch self {
            case .murmur: "A tiny hum, like a mutter"
            case .pillow: "A low, padded thump"
            case .moon: "One round note"
            case .cloud: "A low chord drifting up"
            case .cotton: "Two muffled notes"
            case .dew: "One very small drop"
            case .hush: "Just air"
            case .feather: "Two light brushes"
            case .bubble: "A little glassy bubble"
            case .droplet: "Drops in still water"
            case .pop: "A tiny soap bubble pop"
            case .marble: "Two marbles touching"
            case .felt: "Two warm piano notes"
            case .kalimba: "Bright metal tines"
            case .breath: "A breath in, then out"
            case .halo: "A chord that blooms"
            case .wood: "Two light knocks"
            case .velvet: "Mellow electric piano"
            case .latch: "A crisp little switch"
            case .harp: "A quick run of strings"
            case .off: "Silence"
            }
        }
    }
    enum History: String, Codable, CaseIterable { case off = "Off", month = "For 1 month", year = "For 1 year", forever = "Forever" }
    enum Look: String, Codable, CaseIterable { case light = "White", dark = "Dark", system = "Match my Mac" }

    /// Goes up when a saved setting changes meaning.
    var version = 4
    var didSetup = false
    /// The newest version whose new things this person has seen. Empty for everyone from before 1.5.
    var seenVersion = ""
    /// Looks for a new version when iMutter opens, and every day at noon.
    var checksDaily = true
    var microphone = ""  // empty: the Mac's current input
    var talkKey = Shortcut.talk
    var literalKey = Shortcut.literal
    var usesLiteralKey = true
    var pausesMusic = true
    /// Turns off everything else the Mac plays, too.
    var mutesMac = true
    var sounds = Sounds.murmur
    /// Volume for each sound, 0 to 1.
    var volumes: [String: Double] = [:]
    func volume(_ s: Sounds) -> Double { volumes[s.rawValue] ?? 0.25 }
    var look = Look.light

    var fixesCorrections = true
    var voiceEdits = true
    /// Types nothing until it's sure, instead of typing along.
    var thinkOutLoud = true
    var literal = false
    var onlyMyVoice = false
    var sendIt = true
    /// "New tab", "go to Chrome": does it instead of typing it.
    var doesOrders = true
    /// Phrases the person made up, and what they do.
    var commands: [Command] = []
    /// "Press enter" at the end presses it.
    var pressesEnter = true
    var makesParagraphs = true
    var sendItEverywhere = true
    var sendItApps: [String] = []

    var fillers = CleanRules.Fillers.remove

    var styles = [WritingStyle.friends, .email, .work]
    var styleForApp: [String: String] = ["com.apple.MobileSMS": "Texting", "com.hnc.Discord": "Texting", "net.whatsapp.WhatsApp": "Texting", "com.apple.mail": "Email"]
    var otherStyle = "Everything else"

    var words: [KnownWord] = [KnownWord(word: "iMutter", heardAs: ["I mutter", "eye mutter"])]
    var phrases: [KnownPhrase] = []
    var learnsFromFixes = true
    /// Changes capitals, punctuation and short forms to match how the person fixes them.
    var learnsStyle = true
    /// Uses the app, website and words around the person.
    var usesNearbyText = true
    var snippets = [Snippet(say: "shrug", get: "¯\\_(ツ)_/¯"), Snippet(say: "running late", get: "Running late, be there in [minutes]!")]

    var showsBubble = true
    var side = Side.right
    /// Points across.
    var bubbleSize = 40.0
    var shimmer = true

    var unloadMinutes = LanguageModel.isSmallMac ? 1 : 10  // 0: never
    var unloadsOnLowBattery = true
    var history = History.month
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
            // Before version 3, typing along was the default, so nearly nobody chose it.
            let from = saved["version"] as? Int ?? 1
            // Before version 4, "send it" was off unless someone found it.
            if from < 4 { saved["sendIt"] = nil }
            if from < 3 { saved["thinkOutLoud"] = nil }
            // Before 1.5, these were a day and a week.
            if let kept = saved["history"] as? String, let new = ["For 1 day": Choices.History.month, "For 1 week": .year][kept] { saved["history"] = new.rawValue; historyNote = new == .month ? "a month now, instead of a day" : "a year now, instead of a week" }
            saved["version"] = nil
            for (name, value) in saved where merged[name] != nil {
                let before = merged[name]
                merged[name] = value
                if read(merged) == nil { merged[name] = before }
            }
        }
        choices = read(merged) ?? Choices()
    }

    /// How long history is kept now, if this update made it longer. The tour says so.
    @ObservationIgnored var historyNote: String?
    /// Off in checks that try other settings, so the person's own stay as they are.
    @ObservationIgnored var saves = true
    private func save() { if saves, let data = try? JSONEncoder().encode(choices) { UserDefaults.standard.set(data, forKey: Self.key) } }
}
