import Foundation

/// Combines live words with cleaned-up words. Newly heard words show at once; the language model then
/// replaces the part it has cleaned, while listening carries on.
@MainActor
final class Composer {
    let rules: CleanRules
    /// Text from the dictation just before this one, which edits may reach into.
    var earlier = ""
    private var frozen = ""
    private var clean = ""
    private var used: [String] = []
    private var raw = ""
    private var asked = ""
    private var guessed = "", named = ""
    private var job: Task<Void, Never>?
    private(set) var isBusy = false
    /// Commands were applied, in case the person meant the words themselves.
    private(set) var appliedEdit = false
    var onChange: () -> Void = {}

    init(rules: CleanRules) { self.rules = rules }
    /// Unusual words on the screen, once they've been read.
    var matcher: SoundMatcher?

    private func tidy(_ s: String) async throws -> String { try await Cleaner.clean(s, rules, maybes: matcher?.maybes(s) ?? []) }
    private func needsModel(_ s: String) -> Bool { Cleaner.needsModel(s, rules) || matcher?.maybes(s).isEmpty == false }

    static func changesEarlier(_ words: String) -> Bool { Phrase.matches(#"^\W*(scratch|delete|undo|change|replace|make (that|it)|wait|no|actually|remove|sorry|swap|oops|i meant)\b"#, words) }

    private var done: String { Phrase.join(frozen, clean) }
    private var tail: String { Phrase.dropping(words: aligned(), from: raw) }
    /// Best text right now.
    var text: String { withEarlier(Phrase.join(done, tail)) }
    /// Only what's ready: anything that still has an "um" or a "wait, I meant" in it waits until it's been cleaned.
    var settled: String { withEarlier(Phrase.join(done, Self.sentences(tail).prefix { !needsModel($0) }.joined(separator: " "))) }
    /// Everything understood in this dictation, without what came before it.
    var heard: String { raw }
    /// The words as heard, with nothing cleaned.
    var plain: String { withEarlier(raw) }
    private func withEarlier(_ s: String) -> String { Phrase.join(earlier, s) }

    func hear(_ words: String, quiet: Double) {
        raw = words
        let tail = tail
        // A pause is often the end. Edits need a look at everything, so that starts now instead of after letting go.
        if quiet > 0.25, !isBusy, earlier.isEmpty, tail.isEmpty || tail == asked, words != guessed, Cleaner.hasEdit(words), Phrase.words(words).count > Self.short { guessed = words; prepare() }
        guard earlier.isEmpty, !tail.isEmpty, !isBusy, tail != asked else { return }
        // "Wait, I meant…" isn't finished yet.
        if Phrase.matches(#"\b(wait|no|actually|sorry|(i )?mean|meant|scratch|change|delete|replace|instead|to|with|the|a)\W*$"#, tail) { return }
        // Neither is a quote without its end.
        if Quotes.isOpen(tail) { return }
        let ready = quiet > 0.3 || Phrase.words(tail).count >= 14
        guard ready else { return }
        let reaches = Cleaner.reachesBack(tail)
        if needsModel(tail) || (reaches && !done.isEmpty && needsModel(Phrase.join(clean, tail))) { ask(tail, wide: reaches); return }
        // Words like "target" can be a name. Finding out during a pause means nobody waits for it at the end.
        let now = text
        if quiet > 0.3, now != named, !Brands.unsure(now).isEmpty { named = now; Task { _ = await Brands.settle(now, rules) } }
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
            let out = try? await self.tidy(input)
            isBusy = false
            guard let out, !Task.isCancelled, wide || Self.keepsEnd(out, of: input) else { return }
            clean = out
            used = consumed
            onChange()
        }
    }

    /// The speaker is often in the middle of a sentence, and "…anyway, about this" looks like it has a loose end to tidy away. The last word has to still be there.
    private static func keepsEnd(_ out: String, of said: String) -> Bool {
        let small: Set<String> = ["um", "uh", "like", "so", "and", "period", "comma", "emoji"]
        guard let last = Phrase.words(said).map(Phrase.bare).last(where: { !$0.isEmpty && !small.contains($0) }), !last.contains(where: \.isNumber) else { return true }
        return Phrase.words(out).suffix(3).map(Phrase.bare).contains(last)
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

    /// How long something can be and still be cleaned as a whole at the end.
    private static let short = 32

    /// Starts on the likely ending while the last sound is still being read. If it was right, `finish` gets its answer sooner.
    func prepare() {
        guard !raw.isEmpty, earlier.isEmpty else { return }
        let input = ending()?.input, now = text
        Task {
            if let input { _ = try? await tidy(input) } else { _ = await Brands.settle(now, rules) }
        }
    }

    /// What the model still has to see, and what goes around its answer. Nil if there's nothing for it to do.
    private func ending() -> (head: String, input: String, after: String)? {
        if cleansWhole { return needsModel(raw) ? ("", raw, "") : nil }
        guard !tail.isEmpty else { return nil }
        var head = Phrase.join(frozen, String(clean.dropLast(open.count)).trimmingCharacters(in: .whitespaces))
        var parts = Self.sentences(open.isEmpty ? tail : Phrase.join(open, tail))
        // Only the sentences with something to fix, and the one before if a correction may be about it.
        guard var first = parts.firstIndex(where: needsModel), let last = parts.lastIndex(where: needsModel) else { return nil }
        if Cleaner.reachesBack(Phrase.words(parts[first]).prefix(6).joined(separator: " ")) {
            if first > 0 { first -= 1 } else if let before = Self.sentences(head).last {
                head = String(head.dropLast(before.count)).trimmingCharacters(in: .whitespaces)
                parts[0] = Phrase.join(before, parts[0])
                return (head, parts[...last].joined(separator: " "), parts[(last + 1)...].joined(separator: " "))
            }
        }
        return (Phrase.join(head, parts[..<first].joined(separator: " ")), parts[first...last].joined(separator: " "), parts[(last + 1)...].joined(separator: " "))
    }

    private var cleansWhole: Bool { used.isEmpty && Phrase.words(raw).count <= 60 || Phrase.words(raw).count <= Self.short || Cleaner.hasEdit(raw) }

    nonisolated static func sentences(_ s: String) -> [String] {
        var out: [String] = [], from = s.startIndex
        while let hit = s.range(of: #"(?<!\b(?:Mr|Ms|Dr|St|Mrs))[.?!]\s+"#, options: .regularExpression, range: from..<s.endIndex) {
            out.append(s[from..<hit.upperBound].trimmingCharacters(in: .whitespaces))
            from = hit.upperBound
        }
        if from < s.endIndex { out.append(String(s[from...])) }
        return out
    }

    /// The cleaned sentence that hasn't ended yet.
    private var open: String {
        guard let last = clean.last(where: { !$0.isWhitespace }), !".!?".contains(last) else { return "" }
        return clean.range(of: #"[.!?\n]\s*(?=[^.!?\n]*$)"#, options: .regularExpression).map { String(clean[$0.upperBound...]) } ?? clean
    }

    /// Joins two parts the way the last read has them. A pause can look like the end of a sentence until the next word comes.
    private func seam(_ a: String, _ b: String) -> String {
        guard let last = Phrase.words(a).last, let next = Phrase.words(b).first, let end = last.last, let first = next.first, first.isLetter else { return Phrase.join(a, b) }
        let heard = Phrase.words(raw)
        // Where the two meet in what was heard, looking from the end.
        guard let i = heard.indices.dropLast().last(where: { Phrase.bare(heard[$0]) == Phrase.bare(last) && Phrase.bare(heard[$0 + 1]) == Phrase.bare(next) }) else {
            return ".?!".contains(end) && first.isLowercase ? Phrase.join(a, first.uppercased() + b.dropFirst()) : Phrase.join(a, b)
        }
        var a = a
        if ".?!,".contains(end) { while let c = a.last, ".?!,".contains(c) { a.removeLast() } }
        if let mark = heard[i].last, ".?!,;:".contains(mark) { a.append(mark) }
        let starts = a.last.map { ".?!".contains($0) } ?? true
        return Phrase.join(a, (starts ? first.uppercased() : String(heard[i + 1].first { $0.isLetter } ?? first)) + b.dropFirst())
    }

    /// Several sentences where only the last one has no ending.
    private func ended(_ s: String) -> String {
        if s.last == ".", !s.hasSuffix(".."), let word = Phrase.words(s).last, let said = Phrase.words(raw).last, Phrase.bare(word) == Phrase.bare(said) {
            let start = s.dropLast().range(of: #"[.?!\n]\s*(?=[^.?!\n]*$)"#, options: .regularExpression)?.upperBound ?? s.startIndex
            if said.last == "?" || Phrase.matches(#"^((and|also|so|but|oh|hey|okay|ok|well),? )*(can|could|would|will|do|does|did|are|is|have) (you|we|i|they|he|she|it)\b"#, String(s[start...])) { return s.dropLast() + "?" }
        }
        guard let last = s.last, last.isLetter || last.isNumber, Phrase.words(raw).count > 12, let before = s.range(of: #"[.?!]\s+(?=[^.?!\n]*$)"#, options: .regularExpression) else { return s }
        let asks = Phrase.matches(#"^((and|also|so|but|oh|hey|okay|ok|well),? )*(who|what|when|where|why|how|which|can|could|would|will|do|does|did|is|are|am|was|were|has|have|should|may)\b"#, String(s[before.upperBound...]))
        return s + (asks ? "?" : ".")
    }

    /// The last read can hear a word better than the live one did. Puts those words into the part that's already cleaned.
    /// Returns false when that isn't possible.
    private func settleChanges() -> Bool {
        let now = Phrase.words(raw).map(String.init), end = aligned()
        guard end <= now.count else { return false }
        let new = Array(now[..<end]), a = used.map(Phrase.bare), b = new.map(Phrase.bare)
        var gone: [Int] = [], came: [Int] = []
        for change in b.difference(from: a) { switch change { case .remove(let i, _, _): gone.append(i); case .insert(let i, _, _): came.append(i) } }
        gone.sort()
        came.sort()
        guard gone.count <= max(2, a.count / 12), came.count <= max(2, a.count / 12) else { return false }
        if gone.count == came.count {
            for (i, j) in zip(gone, came) {
                // Whatever was taken back or converted isn't in the text any more, and doesn't need fixing.
                let trim = CharacterSet.punctuationCharacters, old = used[i].trimmingCharacters(in: trim), better = new[j].trimmingCharacters(in: trim), pattern = #"(?<![\w'’])"# + NSRegularExpression.escapedPattern(for: old) + #"(?![\w'’])"#
                guard !old.isEmpty, !better.isEmpty else { continue }
                let count = (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?.numberOfMatches(in: done, range: NSRange(done.startIndex..., in: done)) ?? 0
                if count == 0 { continue }
                // When it was said more than once, it has to be clear which one.
                let same = used.indices.filter { a[$0] == a[i] }
                guard count == same.count, let which = same.firstIndex(of: i) else { return false }
                var at = -1
                func patched(_ s: String) -> String { Phrase.replace(pattern, in: s) { at += 1; return at != which ? nil : $0[0].first!.isUppercase ? better.prefix(1).uppercased() + better.dropFirst() : better } }
                frozen = patched(frozen)
                clean = patched(clean)
            }
        } else if !gone.isEmpty || !came.isEmpty { return false }
        // "And you?" can turn out to be a question only at the very end.
        if end == now.count, let mark = now.last?.last, ".?!".contains(mark), let last = Phrase.words(clean).last, Phrase.bare(last) == b.last {
            while let c = clean.last, ".?!, ".contains(c) { clean.removeLast() }
            clean.append(mark)
        }
        return true
    }

    /// The finished text, once the speaker is done.
    func finish(_ words: String) async -> String {
        var s = await Brands.settle(ended(await finished(words)), rules)
        if isFormal { s = await Cleaner.formal(s, rules) }
        return makesParagraphs && earlier.isEmpty ? await broken(s) : s
    }

    var makesParagraphs = false, isFormal = false
    /// Where paragraphs start, in words, and what's already in the app. Typed text doesn't get new breaks: that would retype all of it.
    private var breaks: Set<Int> = [], printed = ""

    /// What can be typed while the speaker takes a break: everything so far, cleaned as if they were done.
    /// Nil if they aren't finished with a thought like "wait, I meant…", or went on talking meanwhile.
    func printable(_ trimmed: (String) -> String) async -> String? {
        let heard = raw, words = trimmed(heard)
        guard !isFormal, earlier.isEmpty, !words.isEmpty, !Quotes.isOpen(words), !Phrase.matches(#"\b(wait|no|actually|sorry|(i )?mean|meant|scratch|change|delete|replace|instead)\W*$"#, words) else { return nil }
        // The cleaning on its way is usually the one that's needed.
        if isBusy { await job?.value }
        guard raw == heard else { return nil }
        let s = await finish(words)
        guard raw == words || raw == heard else { return nil }
        raw = heard
        return s
    }

    func didPrint(_ s: String) { printed = s }

    private func broken(_ s: String) async -> String {
        guard let parts = Cleaner.splits(s) else { return s }
        func flat(_ s: String) -> [String] { Phrase.words(s).map(Phrase.bare) }
        let before = flat(printed), stays = flat(s).starts(with: before)
        if !stays { breaks = [] }
        let typed = stays ? before.count : 0
        var offsets = [0]
        for part in parts.dropLast() { offsets.append(offsets.last! + Phrase.words(part).count) }
        for i in await Cleaner.starts(parts, rules) where offsets[i] >= typed { breaks.insert(offsets[i]) }
        return zip(parts, offsets).map { ($1 == 0 ? "" : breaks.contains($1) ? "\n\n" : " ") + $0 }.joined()
    }

    private func finished(_ words: String) async -> String {
        raw = words
        guard !words.isEmpty else { job?.cancel(); return earlier }
        if !earlier.isEmpty, Self.changesEarlier(words) {
            job?.cancel()
            if Phrase.matches(#"^\W*(scratch that|undo( that)?|delete that|never ?mind)\W*$"#, words) { appliedEdit = true; return "" }
            if let out = try? await tidy(Phrase.join(earlier, words)) { appliedEdit = Cleaner.reachesBack(words); return out }
        }
        if Phrase.words(words).count > Self.short, isBusy, !Cleaner.hasEdit(words) {
            // The part before this is almost done, so there's no need to start it over.
            await job?.value
        } else { job?.cancel() }
        if Phrase.words(words).count > Self.short, !used.isEmpty, Cleaner.hasEdit(words) || !settleChanges() {
            // Too much changed to patch, or an edit has to be right about all of it, so the whole thing is cleaned again.
            guard needsModel(words), let out = try? await tidy(words) else { return withEarlier(words) }
            note(words, out)
            return withEarlier(out)
        }
        guard let end = ending() else { return withEarlier(cleansWhole ? words : seam(done, tail)) }
        guard let out = try? await tidy(end.input) else { return text }
        note(words, out)
        return withEarlier(end.head.isEmpty && end.after.isEmpty ? out : seam(seam(end.head, out), end.after))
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
