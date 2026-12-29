using System.Globalization;
using System.Text;
namespace iMutter;

/// A word on the screen that sounds like something that was just said.
public sealed record Maybe(string Heard, string Word);

/// Finds names, addresses and code words that sound like what was heard, however they are spelled.
public sealed partial class SoundMatcher {
    private sealed record Term(string Word, string Code, double Weight, int Parts, bool IsAddress, bool IsSplit);
    private sealed record Hit(string Word, double Score, bool IsSure, bool IsCode = false);
    private readonly List<Term> terms = [];
    private readonly System.Collections.Concurrent.ConcurrentDictionary<string, Hit?> seen = new();

    public SoundMatcher(IEnumerable<string> words) {
        foreach (var word in words.Distinct()) {
            var parts = SpokenAs(word); var code = CodeOf(parts); var weight = WeightOf(code);
            if (weight >= 2) terms.Add(new(word, code, weight, parts.Count, word.Contains('.') || word.Contains('@'), parts.Count > 1));
        }
    }

    /// The words with every sure match spelled right.
    public string Fixed(string text) {
        foreach (var m in Enumerable.Reverse(Matches(text))) if (m.Hit.IsSure) text = text[..m.From] + m.Hit.Word + text[m.To..];
        return text;
    }

    /// Matches only the sentence can settle, for the language model.
    public List<Maybe> Maybes(string text) => Matches(text).Where(m => !m.Hit.IsSure).Select(m => new Maybe(text[m.From..m.To], m.Hit.Word)).Distinct().Take(6).ToList();

    private List<(int From, int To, Hit Hit)> Matches(string text) {
        if (terms.Count == 0) return [];
        var words = Text.Rx(@"\S+").Matches(text).Select(m => (At: m.Index, End: m.Index + m.Length, Is: m.Value)).ToList();
        List<(int A, int B, int From, int To, Hit Hit)> found = [];
        for (int i = 0; i < words.Count; i++) for (int n = 1; n <= 7 && i + n <= words.Count; n++) {
            // Names don't run from one sentence into the next, but "Mr. Feinberg" does.
            if (n > 1 && ".!?,;:".Contains(words[i + n - 2].Is[^1]) && words[i + n - 2].Is.Low() is not ("mr." or "mrs." or "ms." or "dr." or "st.")) break;
            var (from, to) = Trimmed(words[i].At, words[i + n - 1].End, text);
            if (from >= to) continue;
            var heard = text[from..to];
            var hit = seen.GetOrAdd(heard, h => Best(h, n));
            if (hit == null) continue;
            // Nobody is called "a coffee".
            if (!hit.IsSure && n == 1 && char.IsLower(heard[0]) && i > 0 && words[i - 1].Is.Low() is "a" or "an" or "the" or "some" or "more" or "my" or "your" or "this" or "any" or "no" or "of" && !hit.IsSure && n == 1 && char.IsLower(heard[0]) && !hit.IsCode && char.IsUpper(hit.Word[0])) continue;
            if (hit.IsSure || !hit.IsCode || IsAboutCode(text, from, to)) found.Add((i, i + n, from, to, hit));
        }
        // The closest match wins wherever two overlap.
        List<(int A, int B, int From, int To, Hit Hit)> kept = [];
        foreach (var f in found.OrderBy(f => f.Hit.Score).ThenByDescending(f => f.B - f.A)) if (!kept.Any(k => k.A < f.B && f.A < k.B)) kept.Add(f);
        return kept.OrderBy(k => k.A).Where(k => k.Hit.Word != text[k.From..k.To]).Select(k => (k.From, k.To, k.Hit)).ToList();
    }

    /// "Get user data" can be something to do, or the name of a function. The words around it tell.
    private static bool IsAboutCode(string s, int from, int to) {
        const string thing = "function|method|variable|class|struct|enum|property|field|constant|file|module|component|view|type|parameter|argument|hook|script|column|key|package|app|site|page|website|link";
        return Phrase.Matches(@"\b(the|a|an|open|call|calls|calling|run|running|rename|renamed|use|uses|using|in|inside|from|into|on|named|called|import|edit|check|on to|" + thing + @")\s+$", s[..from]) || Phrase.Matches(@"^\s+(" + thing + @")\b", s[to..]);
    }

    /// Without the punctuation around it, and without 's.
    private static (int, int) Trimmed(int from, int to, string s) {
        while (from < to && !char.IsLetterOrDigit(s[from]) && !"@#".Contains(s[from])) from++;
        while (from < to && !char.IsLetterOrDigit(s[to - 1])) to--;
        if (to - from >= 2 && s[to - 1] == 's' && s[to - 2] is '\'' or '’' && to - from >= 2 && s[to - 1] == 's') to -= 2;
        return (from, to);
    }

    private Hit? Best(string heard, int words) {
        var parts = SpokenAs(heard); var code = CodeOf(parts); var weight = WeightOf(code);
        if (weight < 1.5 || code == "") return null;
        char first = code[0]; Term? top = null; double least = 0.31;
        foreach (var t in terms) {
            if (words > t.Parts + 2 || Math.Abs(t.Weight - weight) > 0.35 * Math.Max(t.Weight, weight)) continue;
            // Names are rarely misheard right at the start.
            char begin = t.Code[0];
            if (first != 'h' && begin != 'h' && (!IsVowel(first) || !IsVowel(begin)) && Cost(first, begin) > 0.5) continue;
            double score = Distance(code, t.Code) / Math.Max(t.Weight, weight);
            if (score < least || (top != null && score == least && t.Word.Low() == heard.Low())) (top, least) = (t, score);
        }
        if (top == null) return null;
        if (heard == top.Word) return new(heard, -1, true);
        if (top.IsAddress) {
            bool saysIt = heard.Contains('@') || Phrase.Matches(@"\bdot\b|\w\.\w", heard);
            return least <= (saysIt ? 0.16 : 0.05) ? new(top.Word, least, saysIt && least <= 0.13) : null;
        }
        // An ordinary word has to sound almost exactly like it. A name or a word that isn't one has more room.
        var plain = Phrase.Words(heard).Select(w => w.TrimPunct()).ToList();
        bool isStrange = plain.Any(Rules.IsUnknown), isNamed = !isStrange && words == 1 && char.IsUpper(heard[0]) && Rules.IsName(heard);
        if (least > (isStrange ? 0.3 : isNamed ? 0.14 : 0.17)) return null;
        bool isSure = (words == 1 && !top.IsSplit && ((isStrange && least <= 0.2) || (isNamed && heard.Length > 3 && least <= 0.07))) || (heard.Low() == top.Word.Low() && Rules.IsUnknown(heard));
        return new(top.Word, least, isSure, !isStrange && top.IsSplit && Text.Rx("_|^[a-z]{2,}[A-Z]", false).IsMatch(top.Word) && words > 1 && plain.All(w => !Rules.IsProper(w)));
    }

    // MARK: How words sound

    /// "mrfeinberg.com" as mr, feinberg, dot, com. Works for what's on screen and for what was heard.
    public static List<string> SpokenAs(string s) {
        var o = new StringBuilder(); char last = ' ';
        for (int i = 0; i < s.Length; i++) {
            char c = s[i];
            if (char.IsUpper(c) && (char.IsLower(last) || char.IsNumber(last))) o.Append(' ');
            if (char.IsNumber(c) != char.IsNumber(last) && (char.IsLetter(last) || char.IsLetter(c)) && last != ' ') o.Append(' ');
            if (c == '@') o.Append(i == 0 ? " " : " at "); else if (c == '.') o.Append(" dot "); else if (char.IsLetterOrDigit(c)) o.Append(c); else if (c is not ('\'' or '’')) o.Append(' ');
            last = c;
        }
        var words = o.ToString().Low().Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();
        // The dot in "Mr." isn't part of an address.
        if (words.Count > 0 && words[^1] == "dot") words.RemoveAt(words.Count - 1);
        for (int i = words.Count - 1; i > 0; i--) if (words[i] == "dot" && words[i - 1] is "mr" or "mrs" or "ms" or "dr" or "st" && words[i] == "dot") words.RemoveAt(i);
        return words.Where(w => w is not ("underscore" or "dash" or "hyphen" or "slash" or "hashtag")).Select(w => w switch { "mister" => "mr", "missus" => "mrs", "doctor" => "dr", _ => w }).ToList();
    }

    public static string CodeOf(List<string> words) {
        var o = new StringBuilder();
        foreach (var word in words) {
            // "mr" at the front of an address was said as "mister".
            string[] pieces = word == "mr" ? ["mister"] : word == "dr" ? ["doctor"] : word.Length > 5 && word.StartsWith("mr", StringComparison.Ordinal) ? ["mister", word[2..]] : word.Length > 5 && word.StartsWith("dr", StringComparison.Ordinal) && !"aeiouy".Contains(word[2]) ? ["doctor", word[2..]] : [word];
            foreach (var piece in pieces) foreach (var c in word.Length == 1 && word != "a" ? letters.GetValueOrDefault(word[0], word) : OneCode(odd.GetValueOrDefault(piece, piece))) if (o.Length == 0 || o[^1] != c) o.Append(c);
        }
        return o.ToString();
    }

    private static readonly (string, string)[] spellings = [("^kn", "n"), ("^wr", "r"), ("^ps", "s"), ("^x", "z"), ("mb$", "m"), ("mn$", "m"), ("tch", "C"), ("sch", "S"), ("cz", "C"), ("tion", "Sun"), ("sion", "Sun"), ("cia", "Sa"), ("igh", "a"), ("eigh", "e"), ("ough", "o"), ("augh", "o"), ("gh", ""), ("ph", "f"), ("sh", "S"), ("ch", "C"), ("th", "T"), ("ck", "k"), ("wh", "w"), ("qu", "kw"), ("q", "k"), ("dge?", "j"), ("(?<=[aeo])w(?![aeiouy])", ""), ("c(?=[eiy])", "s"), ("c", "k"), ("x", "ks"), ("z", "s"), ("(?<=[aeiouy].|[aeiouy]..)e$", "")];
    /// A rough spelling of one word's sound. Capitals stand for sh, ch and th.
    private static string OneCode(string word) {
        var s = word.Unaccented();
        if (s.Length == 1) return letters.GetValueOrDefault(s[0], s);
        foreach (var (a, b) in spellings) s = Text.Rx(a, false).Replace(s, b);
        var o = new StringBuilder();
        foreach (var c in s) {
            // Long and short vowels blur together, so a run of them counts once.
            if (o.Length > 0 && (o[^1] == c || (IsVowel(c) && IsVowel(o[^1])))) continue;
            o.Append(c);
        }
        return o.ToString();
    }

    private static bool IsVowel(char c) => "aeiouy".Contains(c);
    private static double WeightOf(char c) => IsVowel(c) ? 0.4 : c == 'h' ? 0.3 : 1;
    private static double WeightOf(string code) => code.Sum(WeightOf);
    private static readonly HashSet<(char, char)> alike = [.. new[] { "bp", "dt", "gk", "vf", "vw", "vb", "sS", "SC", "jC", "kC", "jg", "mn", "Tt", "Tf", "Td", "lr" }.SelectMany(p => new[] { (p[0], p[1]), (p[1], p[0]) })];
    private static double Cost(char a, char b) => a == b ? 0 : IsVowel(a) && IsVowel(b) ? 0.2 : alike.Contains((a, b)) ? 0.45 : 1;

    public static double Distance(string a, string b) {
        var row = new double[b.Length + 1];
        for (int j = 0; j < b.Length; j++) row[j + 1] = row[j] + WeightOf(b[j]);
        foreach (var x in a) {
            double last = row[0];
            row[0] += WeightOf(x);
            for (int j = 0; j < b.Length; j++) {
                double keep = row[j + 1];
                row[j + 1] = Math.Min(Math.Min(row[j + 1] + WeightOf(x), row[j] + WeightOf(b[j])), last + Cost(x, b[j]));
                last = keep;
            }
        }
        return row[^1];
    }
}
