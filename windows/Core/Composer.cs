using System.Text.RegularExpressions;
namespace iMutter;

/// Combines live words with cleaned-up words. Newly heard words show at once; the language model then
/// replaces the part it has cleaned, while listening carries on.
public sealed class Composer(CleanRules rules) {
    public CleanRules Rules { get; } = rules;
    /// Text from the dictation just before this one, which edits may reach into.
    public string Earlier = "";
    private string frozen = "", clean = "", raw = "", asked = "", guessed = "", named = "";
    private List<string> used = [];
    private Task? job; private CancellationTokenSource? stopJob;
    public bool IsBusy { get; private set; }
    /// Commands were applied, in case the person meant the words themselves.
    public bool AppliedEdit { get; private set; }
    public Action OnChange = () => { };
    /// Unusual words on the screen, once they've been read.
    public SoundMatcher? Matcher;

    private Task<string> Tidy(string s) => Cleaner.Clean(s, Rules, Matcher?.Maybes(s) ?? []);
    private async Task<string?> TryTidy(string s) { try { return await Tidy(s); } catch { return null; } }
    private bool NeedsModel(string s) => Cleaner.NeedsModel(s, Rules) || Matcher?.Maybes(s).Count > 0;

    public static bool ChangesEarlier(string words) => Phrase.Matches(@"^\W*(scratch|delete|undo|change|replace|make (that|it)|wait|no|actually|remove|sorry|swap|oops|i meant)\b", words);

    private string Done => Phrase.Join(frozen, clean);
    private string Tail => Phrase.Dropping(Aligned(), raw);
    /// Best text right now.
    public string Text => WithEarlier(Phrase.Join(Done, Tail));
    /// Only what's ready: anything that still has an "um" or a "wait, I meant" in it waits until it's been cleaned.
    public string Settled => WithEarlier(Phrase.Join(Done, Sentences(Tail).TakeWhile(s => !NeedsModel(s)).Joined(" ")));
    /// Everything understood in this dictation, without what came before it.
    public string Heard => raw;
    /// The words as heard, with nothing cleaned.
    public string Plain => WithEarlier(raw);
    private string WithEarlier(string s) => Phrase.Join(Earlier, s);

    public void Hear(string words, double quiet) {
        raw = words;
        var tail = Tail;
        // A pause is often the end. Edits need a look at everything, so that starts now instead of after letting go.
        if (quiet > 0.25 && !IsBusy && Earlier == "" && (tail == "" || tail == asked) && words != guessed && Cleaner.HasEdit(words) && Phrase.Words(words).Count > small) { guessed = words; Prepare(); }
        if (Earlier != "" || tail == "" || IsBusy || tail == asked) return;
        // "Wait, I meant…" isn't finished yet.
        if (Phrase.Matches(@"\b(wait|no|actually|sorry|(i )?mean|meant|scratch|change|delete|replace|instead|to|with|the|a)\W*$", tail)) return;
        // Neither is a quote without its end.
        if (Quotes.IsOpen(tail)) return;
        if (!(quiet > 0.3 || Phrase.Words(tail).Count >= 14)) return;
        bool reaches = Cleaner.ReachesBack(tail);
        if (NeedsModel(tail) || (reaches && Done != "" && NeedsModel(Phrase.Join(clean, tail)))) { Ask(tail, reaches); return; }
        // Words like "target" can be a name. Finding out during a pause means nobody waits for it at the end.
        var now = Text;
        if (quiet > 0.3 && now != named && Brands.Unsure(now).Count > 0) { named = now; _ = Brands.Settle(now, Rules); }
    }

    private void Ask(string tail, bool wide) {
        asked = tail;
        // Only the last couple of sentences go to the model, unless the speaker is changing something further back.
        if (wide) { clean = Done; frozen = ""; }
        if (Phrase.Words(clean).Count > (wide ? 160 : 40)) {
            int cut = SentenceStart(clean, wide ? 140 : 25);
            frozen = Phrase.Join(frozen, clean[..cut].TrimBlank());
            clean = clean[cut..];
        }
        var input = Phrase.Join(clean, tail); var consumed = Phrase.Words(raw);
        IsBusy = true;
        var stop = stopJob = new CancellationTokenSource();
        job = Run();
        async Task Run() {
            var made = await TryTidy(input);
            IsBusy = false;
            if (made == null || stop.IsCancellationRequested || !(wide || KeepsEnd(made, input))) return;
            clean = made;
            used = consumed;
            OnChange();
        }
    }

    /// The speaker is often in the middle of a sentence, and "…anyway, about this" looks like it has a loose end to tidy away. The last word has to still be there.
    private static bool KeepsEnd(string made, string said) {
        var last = Phrase.Words(said).Select(Phrase.Bare).LastOrDefault(w => w is not ("" or "um" or "uh" or "like" or "so" or "and" or "period" or "comma" or "emoji"));
        if (last == null || last.Any(char.IsDigit)) return true;
        return Phrase.Words(made).TakeLast(3).Select(Phrase.Bare).Contains(last);
    }

    private static int SentenceStart(string s, int count) {
        int from = s.Length - Math.Min(s.Length, count * 6);
        var m = iMutter.Text.Rx(@"[.!?]\s+").Match(s, from);
        return m.Success ? m.Index + m.Length : from;
    }

    /// How many of the words heard are already in the cleaned text. Re-reading can add or drop a word, so this lines them up by the last few.
    private int Aligned() {
        if (used.Count == 0) return 0;
        var now = Phrase.Words(raw).Select(Phrase.Bare).ToList(); var mark = used.TakeLast(3).Select(Phrase.Bare).ToList();
        foreach (var shift in new[] { 0, -1, 1, -2, 2 }) {
            int end = used.Count + shift;
            if (end >= mark.Count && end <= now.Count && now.GetRange(end - mark.Count, mark.Count).SequenceEqual(mark)) return end;
        }
        return Math.Min(used.Count, now.Count);
    }

    /// How long something can be and still be cleaned as a whole at the end.
    private const int small = 32;

    /// Starts on the likely ending while the last sound is still being read. If it was right, `finish` gets its answer sooner.
    public void Prepare() {
        if (raw == "" || Earlier != "") return;
        if (Ending() is { } end) _ = TryTidy(end.Input); else _ = Brands.Settle(Text, Rules);
    }

    /// What the model still has to see, and what goes around its answer. Nil if there's nothing for it to do.
    private (string Head, string Input, string After)? Ending() {
        if (CleansWhole) return NeedsModel(raw) ? ("", raw, "") : null;
        var tail = Tail;
        if (tail == "") return null;
        var open = Open; var head = Phrase.Join(frozen, clean.DropLast(open.Length).TrimBlank());
        var parts = Sentences(open == "" ? tail : Phrase.Join(open, tail));
        // Only the sentences with something to fix, and the one before if a correction may be about it.
        int first = parts.FindIndex(NeedsModel), last = parts.FindLastIndex(NeedsModel);
        if (first < 0) return null;
        string From(int a, int b) => a >= b ? "" : parts.GetRange(a, b - a).Joined(" ");
        if (Cleaner.ReachesBack(Phrase.Words(parts[first]).Take(6).Joined(" "))) {
            if (first > 0) first--;
            else if (Sentences(head).LastOrDefault() is string before) {
                head = head.DropLast(before.Length).TrimBlank();
                parts[0] = Phrase.Join(before, parts[0]);
                return (head, From(0, last + 1), From(last + 1, parts.Count));
            }
        }
        return (Phrase.Join(head, From(0, first)), From(first, last + 1), From(last + 1, parts.Count));
    }

    private bool CleansWhole { get { int n = Phrase.Words(raw).Count; return (used.Count == 0 && n <= 60) || n <= small || Cleaner.HasEdit(raw); } }

    public static List<string> Sentences(string s) {
        List<string> o = []; int from = 0;
        foreach (Match hit in iMutter.Text.Rx(@"(?<!\b(?:Mr|Ms|Dr|St|Mrs))[.?!]\s+", false).Matches(s)) { o.Add(s[from..(hit.Index + hit.Length)].TrimBlank()); from = hit.Index + hit.Length; }
        if (from < s.Length) o.Add(s[from..]);
        return o;
    }

    /// The cleaned sentence that hasn't ended yet.
    private string Open {
        get {
            if (clean.TrimEnd().LastChar() is not char last || ".!?".Contains(last)) return "";
            var m = iMutter.Text.Rx(@"[.!?\n]\s*(?=[^.!?\n]*$)").Match(clean);
            return m.Success ? clean[(m.Index + m.Length)..] : clean;
        }
    }

    /// Joins two parts the way the last read has them. A pause can look like the end of a sentence until the next word comes.
    private string Seam(string a, string b) {
        if (Phrase.Words(a).LastOrDefault() is not string last || Phrase.Words(b).FirstOrDefault() is not string next || !char.IsLetter(next[0])) return Phrase.Join(a, b);
        char end = last[^1], first = next[0]; var heard = Phrase.Words(raw);
        // Where the two meet in what was heard, looking from the end.
        int i = -1;
        for (int k = heard.Count - 2; k >= 0; k--) if (Phrase.Bare(heard[k]) == Phrase.Bare(last) && Phrase.Bare(heard[k + 1]) == Phrase.Bare(next)) { i = k; break; }
        if (i < 0) return ".?!".Contains(end) && char.IsLower(first) ? Phrase.Join(a, b.UpFirst()) : Phrase.Join(a, b);
        if (".?!,".Contains(end)) a = a.TrimEndOf(".?!,");
        if (heard[i].LastChar().Is(".?!,;:")) a += heard[i][^1];
        bool starts = a == "" || a.LastChar().Is(".?!");
        var letter = heard[i + 1].Where(char.IsLetter).Cast<char?>().FirstOrDefault() ?? first;
        return Phrase.Join(a, starts ? b.UpFirst() : letter + b.DropFirst());
    }

    /// Several sentences where only the last one has no ending.
    private string Ended(string s) {
        if (s.EndsWith('.') && !s.EndsWith("..", StringComparison.Ordinal) && Phrase.Words(s).LastOrDefault() is string word && Phrase.Words(raw).LastOrDefault() is string said && Phrase.Bare(word) == Phrase.Bare(said)) {
            var cut = iMutter.Text.Rx(@"[.?!\n]\s*(?=[^.?!\n]*$)").Match(s.DropLast()); int start = cut.Success ? cut.Index + cut.Length : 0;
            if (said[^1] == '?' || Phrase.Matches(@"^((and|also|so|but|oh|hey|okay|ok|well),? )*(can|could|would|will|do|does|did|are|is|have) (you|we|i|they|he|she|it)\b", s[start..])) return s.DropLast() + "?";
        }
        if (s == "" || !char.IsLetterOrDigit(s[^1]) || Phrase.Words(raw).Count <= 12) return s;
        var before = iMutter.Text.Rx(@"[.?!]\s+(?=[^.?!\n]*$)").Match(s);
        if (!before.Success) return s;
        return s + (Phrase.Matches(@"^((and|also|so|but|oh|hey|okay|ok|well),? )*(who|what|when|where|why|how|which|can|could|would|will|do|does|did|is|are|am|was|were|has|have|should|may)\b", s[(before.Index + before.Length)..]) ? "?" : ".");
    }

    /// The last read can hear a word better than the live one did. Puts those words into the part that's already cleaned.
    /// Returns false when that isn't possible.
    private bool SettleChanges() {
        var now = Phrase.Words(raw); int end = Aligned();
        if (end > now.Count) return false;
        var fresh = now.GetRange(0, end); List<string> a = used.Select(Phrase.Bare).ToList(), b = fresh.Select(Phrase.Bare).ToList();
        var (gone, came) = Difference(a, b);
        if (gone.Count > Math.Max(2, a.Count / 12) || came.Count > Math.Max(2, a.Count / 12) || gone.Count != came.Count) return false;
        foreach (var (i, j) in gone.Zip(came)) {
            // Whatever was taken back or converted isn't in the text any more, and doesn't need fixing.
            string old = used[i].TrimPunct(), better = fresh[j].TrimPunct();
            if (old == "" || better == "") continue;
            var pattern = @"(?<![\w'’])" + Regex.Escape(old) + @"(?![\w'’])";
            int count = iMutter.Text.Rx(pattern).Matches(Done).Count;
            if (count == 0) continue;
            // When it was said more than once, it has to be clear which one.
            var same = Enumerable.Range(0, a.Count).Where(k => a[k] == a[i]).ToList(); int which = same.IndexOf(i);
            if (count != same.Count || which < 0) return false;
            int at = -1;
            string Patched(string s) => Phrase.Replace(pattern, s, p => { at++; return at != which ? null : char.IsUpper(p[0][0]) ? better.UpFirst() : better; });
            frozen = Patched(frozen);
            clean = Patched(clean);
        }
        // "And you?" can turn out to be a question only at the very end.
        if (end == now.Count && end > 0 && now[^1].LastChar().Is(".?!") && Phrase.Words(clean).LastOrDefault() is string last && Phrase.Bare(last) == b[^1]) clean = clean.TrimEndOf(".?!, ") + now[^1][^1];
        return true;
    }

    /// Which words went away and which are new, by their places.
    private static (List<int> Gone, List<int> Came) Difference(List<string> a, List<string> b) {
        var l = new int[a.Count + 1, b.Count + 1];
        for (int i = a.Count - 1; i >= 0; i--) for (int j = b.Count - 1; j >= 0; j--) l[i, j] = a[i] == b[j] ? l[i + 1, j + 1] + 1 : Math.Max(l[i + 1, j], l[i, j + 1]);
        List<int> gone = [], came = []; int x = 0, y = 0;
        while (x < a.Count || y < b.Count) {
            if (x < a.Count && y < b.Count && a[x] == b[y]) { x++; y++; }
            else if (y >= b.Count || (x < a.Count && l[x + 1, y] >= l[x, y + 1])) gone.Add(x++);
            else came.Add(y++);
        }
        return (gone, came);
    }

    /// The finished text, once the speaker is done.
    public async Task<string> Finish(string words) {
        var s = await Brands.Settle(Ended(await Finished(words)), Rules);
        if (IsFormal) s = await Cleaner.Formal(s, Rules);
        return MakesParagraphs && Earlier == "" ? await Broken(s) : s;
    }

    public bool MakesParagraphs, IsFormal;
    /// Where paragraphs start, in words, and what's already in the app. Typed text doesn't get new breaks: that would retype all of it.
    private HashSet<int> breaks = []; private string printed = "";

    /// What can be typed while the speaker takes a break: everything so far, cleaned as if they were done.
    /// Nil if they aren't finished with a thought like "wait, I meant…", or went on talking meanwhile.
    public async Task<string?> Printable(Func<string, string> trimmed) {
        string heard = raw, words = trimmed(heard);
        if (IsFormal || Earlier != "" || words == "" || Quotes.IsOpen(words) || Phrase.Matches(@"\b(wait|no|actually|sorry|(i )?mean|meant|scratch|change|delete|replace|instead)\W*$", words)) return null;
        // The cleaning on its way is usually the one that's needed.
        if (IsBusy && job != null) await job;
        if (raw != heard) return null;
        var s = await Finish(words);
        if (raw != words && raw != heard) return null;
        raw = heard;
        return s;
    }

    public void DidPrint(string s) => printed = s;

    private async Task<string> Broken(string s) {
        if (Cleaner.Splits(s) is not { } parts) return s;
        static List<string> Flat(string s) => Phrase.Words(s).Select(Phrase.Bare).ToList();
        List<string> before = Flat(printed), all = Flat(s); bool stays = all.Count >= before.Count && all.Take(before.Count).SequenceEqual(before);
        if (!stays) breaks = [];
        int typed = stays ? before.Count : 0;
        List<int> offsets = [0];
        foreach (var part in parts.SkipLast(1)) offsets.Add(offsets[^1] + Phrase.Words(part).Count);
        foreach (var i in await Cleaner.Starts(parts, Rules)) if (offsets[i] >= typed) breaks.Add(offsets[i]);
        return parts.Zip(offsets).Select(p => (p.Second == 0 ? "" : breaks.Contains(p.Second) ? "\n\n" : " ") + p.First).Joined();
    }

    private async Task<string> Finished(string words) {
        raw = words;
        if (words == "") { Cancel(); return Earlier; }
        if (Earlier != "" && ChangesEarlier(words)) {
            Cancel();
            if (Phrase.Matches(@"^\W*(scratch that|undo( that)?|delete that|never ?mind)\W*$", words)) { AppliedEdit = true; return ""; }
            if (await TryTidy(Phrase.Join(Earlier, words)) is string changed) { AppliedEdit = Cleaner.ReachesBack(words); return changed; }
        }
        // The part before this is almost done, so there's no need to start it over.
        if (Phrase.Words(words).Count > small && IsBusy && !Cleaner.HasEdit(words)) { if (job != null) await job; } else Cancel();
        if (Phrase.Words(words).Count > small && used.Count > 0 && (Cleaner.HasEdit(words) || !SettleChanges())) {
            // Too much changed to patch, or an edit has to be right about all of it, so the whole thing is cleaned again.
            if (!NeedsModel(words) || await TryTidy(words) is not string whole) return WithEarlier(words);
            Note(words, whole);
            return WithEarlier(whole);
        }
        if (Ending() is not { } end) return WithEarlier(CleansWhole ? words : Seam(Done, Tail));
        if (await TryTidy(end.Input) is not string made) return Text;
        Note(words, made);
        return WithEarlier(end.Head == "" && end.After == "" ? made : Seam(Seam(end.Head, made), end.After));
    }

    private void Note(string said, string got) {
        const string pattern = @"\b(scratch that|delete the last|change \w+ to|strike that|forget that)\b";
        AppliedEdit = Phrase.Matches(pattern, said) && !Phrase.Matches(pattern, got);
    }

    public void Cancel() => stopJob?.Cancel();
    /// Literal mode: no cleaning at all.
    public void HearOnly(string words) => raw = words;
    public string PlainOf(string words) => WithEarlier(words);
}
