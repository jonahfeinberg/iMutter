using System.Text.RegularExpressions;
namespace iMutter;

/// What's around the person while they talk: the website, the kind of box, and unusual words that are showing.
/// It's read when they start talking, used for that one dictation, and never saved.
public sealed class Screen {
    public string Site = "", Text = "";
    public Box Box = Box.Text;

    public static Box Kind(string about, bool isOutsidePage = false) {
        if (Phrase.Matches(@"\be-?mail( address)?\b|\brecipients?\b", about) && !Phrase.Matches(@"\b(body|message|write|compose|search)\b", about)) return Box.Email;
        if (Phrase.Matches(@"\burl\b|\blink\b|website|web address|address and search|address bar|smart search|enter address", about)) return Box.Address;
        return Phrase.Matches(@"search|find\b", about) ? Box.Search : Box.Text;
    }

    /// The website and app themselves, like Notion or Figma.
    public List<string> Owners(string app) {
        List<string> o = []; var parts = Site.Split('.', StringSplitOptions.RemoveEmptyEntries); var name = parts.Length > 1 ? parts[^2] : "";
        if (Site != "") o.Add(Site.StartsWith("www.", StringComparison.Ordinal) ? Site[4..] : Site);
        if (name.Length > 3) o.Add(name.UpFirst());
        if (app.Length > 3 && !app.Contains(' ')) o.Add(app);
        return o;
    }

    /// Names, addresses, handles, file names and code words. Ordinary words are left out, since those are heard right anyway.
    public static List<string> Terms(string text) {
        List<string> o = []; HashSet<string> seen = [];
        void Add(string s) { if (s.Length is > 2 and < 48 && seen.Add(s)) o.Add(s); }
        void Each(string pattern, Action<string> use, bool any = false) { foreach (Match m in iMutter.Text.Rx(pattern, any).Matches(text)) use(m.Value); }
        Each(@"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", Add);
        Each(@"\b(?:[a-z0-9-]+\.)+(?:com|org|net|io|dev|edu|gov|app|co|ai|me|tv|us|uk|ca|info|xyz|gg|ink|place|studio|design)\b", s => { s = s.Low(); Add(s.StartsWith("www.", StringComparison.Ordinal) ? s[4..] : s); }, true);
        Each(@"\b[A-Za-z][A-Za-z0-9_-]*\.(?:swift|py|js|ts|tsx|jsx|html|css|json|md|txt|pdf|docx?|xlsx?|csv|png|jpe?g|java|cpp|cs|c|h|rb|go|rs|sh|zip|mov|mp4)\b", s => {
            Add(s);
            // People often leave the ending off.
            var stem = s[..s.LastIndexOf('.')];
            if (stem.DropFirst().HasUpper()) Add(stem);
        });
        Each(@"\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b|\b[a-z]+(?:[A-Z][a-z0-9]+)+\b", Add);
        Each(@"(?<![\w.])@[A-Za-z][\w.]{2,}", Add);
        // Capitals in the middle, such as iMutter or GitHub, and names.
        int tries = 0;
        foreach (var piece in text.SplitBy(c => !char.IsLetter(c) && !"'’-".Contains(c))) {
            var word = piece.Trim('\'', '’', '-');
            if (word.Length is <= 2 or >= 24 || !word.HasUpper()) continue;
            if (word.EndsWith("'s", StringComparison.Ordinal) || word.EndsWith("’s", StringComparison.Ordinal)) word = word[..^2];
            if (word.Length <= 2 || seen.Contains(word) || o.Count >= 160 || tries >= 600) continue;
            tries++;
            var inside = word[1..];
            if (inside.HasUpper() && inside.Any(char.IsLower)) { if (!word.Contains('-')) Add(word); continue; }
            if (inside.All(c => char.IsLower(c) || "'’-".Contains(c)) && char.IsUpper(word[0]) && Rules.IsName(word)) Add(word);
        }
        return o;
    }
}

public static class Learning {
    /// Names the person fixed: what was heard, and what they changed it to.
    public static List<(string Heard, string Meant)> Fixes(string old, string now) {
        List<string> a = Phrase.Words(old), b = Phrase.Words(now); List<(string, string)> o = [];
        if (a.Count <= 1 || Math.Abs(a.Count - b.Count) > 6) return o;
        foreach (var (p, q) in a.Zip(b)) {
            string x = p.TrimPunct(), y = q.TrimPunct();
            if (x == y || x.Length <= 2 || y.Length <= 2 || !char.IsUpper(y[0]) || Phrase.Bare(x) == Phrase.Bare(y) || !Rules.IsProper(y)) continue;
            if (Phrase.Distance(x.Low(), y.Low()) > Math.Max(2, y.Length / 2) && Phrase.Distance(Rules.Sound(x), Rules.Sound(y)) > 1) continue;
            // Only a word that isn't one at all gets replaced from now on. "Tuesday" to "Thursday" is just a change of plan.
            if (Rules.IsUnknown(x)) o.Add((x, y));
        }
        return o;
    }
}
