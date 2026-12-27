import Foundation

/// Combines live words with cleaned-up words. Newly heard words show at once; the language model then
/// replaces the part it has cleaned, while listening carries on.
@MainActor
final class Composer {
    private let rules: CleanRules
    /// Text from the dictation just before this one, which edits may reach into.
    var earlier = ""
    private let names: [String]
    private var frozen = ""
    private var clean = ""
    private var used: [String] = []
    private var raw = ""
    private var asked = ""
    private var job: Task<Void, Never>?
    private(set) var isBusy = false
    /// Commands were applied, in case the person meant the words themselves.
    private(set) var appliedEdit = false
    var onChange: () -> Void = {}

    init(rules: CleanRules, names: [String] = []) { self.rules = rules; self.names = names }

    static func changesEarlier(_ words: String) -> Bool { Phrase.matches(#"^\W*(scratch|delete|undo|change|replace|make (that|it)|wait|no|actually|remove|sorry|swap|oops|i meant)\b"#, words) }

    private var done: String { Phrase.join(frozen, clean) }
    private var tail: String { Phrase.dropping(words: aligned(), from: raw) }
    /// Best text right now.
    var text: String { withEarlier(Phrase.join(done, tail)) }
    /// The words as heard, with nothing cleaned.
    var plain: String { withEarlier(raw) }
    private func withEarlier(_ s: String) -> String { Phrase.join(earlier, s) }

    func hear(_ words: String, quiet: Double) {
        raw = words
        let tail = tail
        guard earlier.isEmpty, !tail.isEmpty, !isBusy, tail != asked else { return }
        // "Wait, I meant…" isn't finished yet.
        if Phrase.matches(#"\b(wait|no|actually|sorry|(i )?mean|meant|scratch|change|delete|replace|instead|to|with|the|a)\W*$"#, tail) { return }
        let ready = quiet > 0.3 || Phrase.words(tail).count >= 14
        guard ready else { return }
        let reaches = Cleaner.reachesBack(tail)
        if Cleaner.needsModel(tail, rules) || (reaches && !done.isEmpty && Cleaner.needsModel(Phrase.join(clean, tail), rules)) { ask(tail, wide: reaches) }
    }

    private func ask(_ tail: String, wide: Bool) {
        asked = tail
        // Only the last couple of sentences go to the model, unless the speaker is changing something further back.
        if wide { clean = done; frozen = "" }
        let words = Phrase.words(clean)
        if words.count > (wide ? 160 : 40) {
            let cut = Self.sentenceStart(clean, keeping: wide ? 140 : 25)
            frozen = Phrase.join(frozen, String(clean[..<cut]).trimmingCharacters(in: .whitespaces))
            clean = String(clean[cut...])
        }
        let input = Phrase.join(clean, tail), consumed = Phrase.words(raw).map(String.init)
        isBusy = true
        job = Task {
            let out = try? await Cleaner.clean(input, rules, names: names)
            isBusy = false
            guard let out, !Task.isCancelled else { return }
            clean = out
            used = consumed
            onChange()
        }
    }

    private static func sentenceStart(_ s: String, keeping count: Int) -> String.Index {
        let from = s.index(s.endIndex, offsetBy: -min(s.count, count * 6))
        return s.range(of: #"[.!?]\s+"#, options: .regularExpression, range: from..<s.endIndex)?.upperBound ?? from
    }

    /// How many of the words heard are already in the cleaned text. Re-reading can add or drop a word, so this lines them up by the last few.
    private func aligned() -> Int {
        let now = Phrase.words(raw).map(Phrase.bare), before = used.map(Phrase.bare)
        guard before.count > 0 else { return 0 }
        let mark = Array(before.suffix(3))
        for shift in [0, -1, 1, -2, 2] {
            let end = before.count + shift
            if end >= mark.count, end <= now.count, Array(now[(end - mark.count)..<end]) == mark { return end }
        }
        return min(before.count, now.count)
    }

    /// The finished text, once the speaker is done.
    func finish(_ words: String, finalCheck: Bool) async -> String {
        job?.cancel()
        raw = words
        guard !words.isEmpty else { return earlier }
        let reaches = !earlier.isEmpty && Self.changesEarlier(words)
        if reaches {
            if Phrase.matches(#"^\W*(scratch that|undo( that)?|delete that|never ?mind)\W*$"#, words) { appliedEdit = true; return "" }
            if let out = try? await Cleaner.clean(Phrase.join(earlier, words), rules, names: names) { appliedEdit = Cleaner.reachesBack(words); return out }
        }
        let count = Phrase.words(words).count
        if finalCheck || used.isEmpty, count <= 150 {
            guard Cleaner.needsModel(words, rules) else { return withEarlier(words) }
            if let out = try? await Cleaner.clean(words, rules, names: names) { note(words, out); return withEarlier(out) }
        }
        let rest = tail
        guard !rest.isEmpty else { return withEarlier(done) }
        if Cleaner.needsModel(rest, rules), let out = try? await Cleaner.clean(Phrase.join(clean, rest), rules, names: names) { note(rest, out); return withEarlier(Phrase.join(frozen, out)) }
        return withEarlier(Phrase.join(done, rest))
    }

    private func note(_ said: String, _ got: String) {
        let pattern = #"\b(scratch that|delete the last|change \w+ to|strike that|forget that)\b"#
        appliedEdit = Phrase.matches(pattern, said) && !Phrase.matches(pattern, got)
    }

    func cancel() { job?.cancel() }
    /// Literal mode: no cleaning at all.
    func hearOnly(_ words: String) { raw = words }
    func plain(_ words: String) -> String { withEarlier(words) }
}
