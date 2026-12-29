using System.Text.RegularExpressions;
namespace iMutter;

/// Phrases that were heard wrong once, so they come out right from then on.
public static class Phrases {
    /// What changed between what was typed and what the person wanted, in pieces short enough to remember.
    public static List<KnownPhrase> Changes(string old, string now) {
        List<string> a = Phrase.Words(old), b = Phrase.Words(now);
        if (a.Count == 0 || b.Count == 0 || a.Count >= 600 || b.Count >= 600) return [];
        static string Bare(string s) { var t = s.TrimPunctSpace().Replace('’', '\''); return IsMixed(t) ? t : t.Low(); }
        // Lines the words up. Whatever doesn't line up was changed.
        string[] x = a.Select(Bare).ToArray(), y = b.Select(Bare).ToArray();
        var lg = new int[a.Count + 1, b.Count + 1];
        for (int p = a.Count - 1; p >= 0; p--) for (int q = b.Count - 1; q >= 0; q--) lg[p, q] = x[p] == y[q] ? lg[p + 1, q + 1] + 1 : Math.Max(lg[p + 1, q], lg[p, q + 1]);
        List<KnownPhrase> found = []; int i = 0, j = 0;
        while (i < a.Count || j < b.Count) {
            if (i < a.Count && j < b.Count && x[i] == y[j]) { i++; j++; continue; }
            int from = i, to = j;
            while (i < a.Count || j < b.Count) {
                if (i < a.Count && j < b.Count && x[i] == y[j]) break;
                if (j >= b.Count || (i < a.Count && lg[i + 1, j] >= lg[i, j + 1])) i++; else j++;
            }
            // Something added or taken out isn't something heard wrong.
            if (!(i > from && j > to && i - from <= 8 && j - to <= 8)) continue;
            int end = i, last = j;
            // One everyday word, like "there", can't be changed everywhere. It needs the word next to it.
            bool isPlain = a.GetRange(from, i - from).All(s => { var w = s.TrimPunctSpace(); return !Rules.IsUnknown(w) || w.Length < 3; }) && (i - from == 1 || a.GetRange(from, i - from).Joined().Length < 6);
            if (isPlain) {
                if (i < a.Count && j < b.Count) (end, last) = (i + 1, j + 1); else if (from > 0 && to > 0) (from, to) = (from - 1, to - 1); else continue;
            }
            string heard = a.GetRange(from, end - from).Joined(" ").TrimPunctSpace(), meant = b.GetRange(to, last - to).Joined(" ").TrimPunctSpace();
            if (heard == "" || meant == "" || heard == meant) continue;
            // The capital at the start of a sentence isn't part of it.
            if (from == 0 || a[from - 1].LastChar().Is(".?!")) (heard, meant) = (Small(heard), Small(meant));
            if (!found.Any(f => f.Heard.Low() == heard.Low())) found.Add(new() { Heard = heard, Meant = meant });
        }
        return found;
    }

    private static readonly HashSet<string> dates = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"];
    private static readonly HashSet<string> small = ["a", "an", "in", "on", "is", "as", "at", "it", "of", "if", "his", "has", "was", "us", "he", "i", "am", "me", "my"];

    /// It sounds the same, so it was probably heard wrong. "Tuesday" to "Thursday" is more likely a change of plans, and that shouldn't happen every time.
    public static bool WasMisheard(KnownPhrase one, string raw) {
        static List<string> Plain(string s) => Phrase.Words(s).Select(w => w.Low().TrimPunctSpace().Replace('’', '\'')).Where(w => w != "").ToList();
        static string Digits(string s) => new(s.Where(char.IsDigit).ToArray());
        // If the cleaning put it there, it wasn't heard at all.
        if (!(" " + Plain(raw).Joined(" ") + " ").Contains(" " + Plain(one.Heard).Joined(" ") + " ") || Digits(one.Heard) != Digits(one.Meant)) return false;
        // Only the sounds that aren't vowels.
        static string Bones(List<string> s) { var o = ""; foreach (var c in Rules.Sound(new(s.Joined().Where(char.IsLetter).ToArray()))) if (!"aeiou".Contains(c) && o.LastChar() != c) o += c; return o; }
        List<string> from = Plain(one.Heard), to = Plain(one.Meant); string a = Bones(from), b = Bones(to);
        if (a == "" || b == "") return false;
        // Names and other words of their own are heard a little differently every time.
        bool isSpecial = Phrase.Words(one.Meant).Any(s => { string w = s.TrimPunctSpace(), low = w.Low(); return !from.Contains(low) && !dates.Contains(low) && (IsMixed(w) || Rules.IsUnknown(w) || (w != "" && char.IsUpper(w[0]) && Rules.IsName(w))); });
        if (isSpecial) return a == b || (Math.Min(a.Length, b.Length) > 2 && Phrase.Distance(a, b) <= 1);
        if (a != b) return false;
        // "Run" and "ran", or "in" and "on", sound alike too, but that's someone changing their words.
        return from.Count != to.Count || !from.Zip(to).Any(p => p.First != p.Second && (small.Contains(p.First) || small.Contains(p.Second) || Lexicon.Root(p.First) == Lexicon.Root(p.Second)));
    }

    /// iPhone, GitHub, NASA: capitals that are part of the word.
    private static bool IsMixed(string s) => s.DropFirst().HasUpper();
    private static string Small(string s) {
        string first = s.PrefixWhile(c => !char.IsWhiteSpace(c)), plain = first.Replace('’', '\'');
        return IsMixed(first) || plain == "I" || plain.StartsWith("I'", StringComparison.Ordinal) || Rules.IsName(first) ? s : s.LowFirst();
    }

    /// Adds one. A newer one wins over what was there before.
    public static List<KnownPhrase> Add(KnownPhrase one, IEnumerable<KnownPhrase> all) {
        static bool Same(string x, string y) => x.Low() == y.Low();
        return [.. all.Where(p => !(Same(p.Heard, one.Heard) || (Same(p.Heard, one.Meant) && Same(p.Meant, one.Heard)))), one];
    }

    public static string Fix(string text, IEnumerable<KnownPhrase> all) {
        var s = text;
        // The longest first, since it knows the most.
        foreach (var one in all.OrderByDescending(p => p.Heard.Length)) {
            var words = Phrase.Words(one.Heard).Select(w => Regex.Replace(Regex.Escape(w), "['’]", "['’]")).ToList();
            if (words.Count == 0 || one.Meant == "") continue;
            int inside = one.Meant.IndexOf(one.Heard, StringComparison.OrdinalIgnoreCase);
            foreach (var hit in Text.Rx(@"(?<![\w@/])" + words.Joined(@",?\s+") + @"(?![\w@]|['’]\w)").Matches(s).ToArray().Reverse()) {
                // It's already right. "Ann" to "Mary Ann" shouldn't make "Mary Mary Ann".
                if (inside >= 0) {
                    int from = hit.Index - inside;
                    if (from >= 0 && from + one.Meant.Length <= s.Length && s.Substring(from, one.Meant.Length).Low() == one.Meant.Low()) continue;
                }
                var put = one.Meant;
                if (!IsMixed(put.PrefixWhile(c => !char.IsWhiteSpace(c))) && Phrase.Matches(@"(?:^|[.?!\n][""”’)]?)\s*$", s[..hit.Index]) && char.IsUpper(hit.Value[0])) put = put.UpFirst();
                s = s[..hit.Index] + put + s[(hit.Index + hit.Length)..];
            }
        }
        return s;
    }
}
