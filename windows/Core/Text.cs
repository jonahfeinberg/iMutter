using System.Collections.Concurrent;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace iMutter;

/// Small string helpers, so the rules read the same as they do in the Mac version.
public static class Text {
    private static readonly Dictionary<char, char> accents = Accents("AÀÁÂÃÄÅĀĂĄǍǞǠǺȀȂȦḀẠẢẤẦẨẪẬẮẰẲẴẶ", "BḂḄḆ", "CÇĆĈĊČḈ", "DĎḊḌḎḐḒĐ", "EÈÉÊËĒĔĖĘĚȄȆȨḔḖḘḚḜẸẺẼẾỀỂỄỆ", "FḞ", "GĜĞĠĢǦǴḠ", "HĤȞḢḤḦḨḪ", "IÌÍÎÏĨĪĬĮİǏȈȊḬḮỈỊ", "JĴ", "KĶǨḰḲḴ", "LĹĻĽḶḸḺḼŁ", "MḾṀṂ", "NÑŃŅŇǸṄṆṈṊ", "OÒÓÔÕÖŌŎŐƠǑǪǬȌȎȪȬȮȰṌṎṐṒỌỎỐỒỔỖỘỚỜỞỠỢØ", "PṔṖ", "RŔŖŘȐȒṘṚṜṞ", "SŚŜŞŠȘṠṢṤṦṨ", "TŢŤȚṪṬṮṰ", "UÙÚÛÜŨŪŬŮŰŲƯǓǕǗǙǛȔȖṲṴṶṸṺỤỦỨỪỬỮỰ", "VṼṾ", "WŴẀẂẄẆẈ", "XẊẌ", "YÝŶŸȲẎỲỴỶỸ", "ZŹŻŽẐẒẔ", "aàáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ", "bḃḅḇ", "cçćĉċčḉ", "dďḋḍḏḑḓđ", "eèéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ", "fḟ", "gĝğġģǧǵḡ", "hĥȟḣḥḧḩḫẖ", "iìíîïĩīĭįǐȉȋḭḯỉịı", "jĵǰ", "kķǩḱḳḵ", "lĺļľḷḹḻḽł", "mḿṁṃ", "nñńņňǹṅṇṉṋ", "oòóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợø", "pṕṗ", "rŕŗřȑȓṙṛṝṟ", "sśŝşšșṡṣṥṧṩ", "tţťțṫṭṯṱẗ", "uùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự", "vṽṿ", "wŵẁẃẅẇẉẘ", "xẋẍ", "yýÿŷȳẏẙỳỵỷỹ", "zźżžẑẓẕ");
    private static Dictionary<char, char> Accents(params string[] all) { var o = new Dictionary<char, char>(); foreach (var a in all) foreach (var c in a.AsSpan(1)) o[c] = a[0]; return o; }
    /// "Dvořák" as "Dvorak".
    public static string Unaccented(this string s) => s.All(char.IsAscii) ? s : new(s.Where(c => c is < '\u0300' or > '\u036F').Select(c => accents.GetValueOrDefault(c, c)).ToArray());
    private static readonly ConcurrentDictionary<(string, bool), Regex> made = new();

    /// Regular expressions are kept, since making one is much slower than using it.
    public static Regex Rx(string pattern, bool ignoresCase = true) => made.GetOrAdd((pattern, ignoresCase), k => new Regex(
        k.Item2 ? BothCases(k.Item1) : k.Item1, RegexOptions.CultureInvariant | (k.Item2 ? RegexOptions.IgnoreCase : 0), TimeSpan.FromSeconds(5)));

    /// On the Mac, "a capital letter" means any letter while capitals are ignored. .NET doesn't do that by itself.
    private static string BothCases(string p) {
        if (!p.Contains(@"\p{Lu}") && !p.Contains(@"\p{Ll}")) return p;
        var o = new StringBuilder();
        var strict = new Stack<bool>();
        bool inClass = false, isStrict = false;
        for (int i = 0; i < p.Length; i++) {
            if (p[i] == '\\') {
                if (!isStrict && i + 5 < p.Length && p.AsSpan(i, 6) is @"\p{Lu}" or @"\p{Ll}") {
                    if (isStrict) o.Append(p, i, 6); else o.Append(inClass ? @"\p{Lu}\p{Ll}" : @"[\p{Lu}\p{Ll}]");
                    i += 5; continue;
                }
                o.Append(p[i]); if (i + 1 < p.Length) o.Append(p[++i]);
                continue;
            }
            if (inClass) { if (p[i] == ']') inClass = false; }
            else if (p[i] == '[') inClass = true;
            else if (p[i] == '(') { strict.Push(isStrict); if (string.CompareOrdinal(p, i, "(?-i:", 0, 5) == 0) isStrict = true; }
            else if (p[i] == ')' && strict.Count > 0) isStrict = strict.Pop();
            o.Append(p[i]);
        }
        return o.ToString();
    }

    public static string Low(this string s) => s.ToLowerInvariant();
    public static string Up(this string s) => s.ToUpperInvariant();
    public static string UpFirst(this string s) { if (s.Length == 0) return s; int n = char.IsHighSurrogate(s[0]) && s.Length > 1 ? 2 : 1; return s[..n].ToUpperInvariant() + s[n..]; }
    public static string LowFirst(this string s) => s.Length == 0 ? s : char.ToLowerInvariant(s[0]) + s[1..];
    public static string Prefix(this string s, int n) => n <= 0 ? "" : n >= s.Length ? s : s[..n];
    public static string Suffix(this string s, int n) => n <= 0 ? "" : n >= s.Length ? s : s[^n..];
    public static string DropFirst(this string s, int n = 1) => n >= s.Length ? "" : s[Math.Max(0, n)..];
    public static string DropLast(this string s, int n = 1) => n >= s.Length ? "" : s[..^Math.Max(0, n)];
    public static string PrefixWhile(this string s, Func<char, bool> f) { int i = 0; while (i < s.Length && f(s[i])) i++; return s[..i]; }
    public static string DropWhile(this string s, Func<char, bool> f) { int i = 0; while (i < s.Length && f(s[i])) i++; return s[i..]; }
    public static char? FirstChar(this string s) => s.Length == 0 ? null : s[0];
    public static char? LastChar(this string s) => s.Length == 0 ? null : s[^1];
    public static bool Is(this char? c, string any) => c is char x && any.Contains(x);
    public static string TrimPunct(this string s) => TrimBy(s, char.IsPunctuation);
    public static string TrimPunctSpace(this string s) => TrimBy(s, c => char.IsPunctuation(c) || char.IsWhiteSpace(c));
    public static string TrimBy(this string s, Func<char, bool> f) { int a = 0, b = s.Length; while (a < b && f(s[a])) a++; while (b > a && f(s[b - 1])) b--; return s[a..b]; }
    public static string TrimEndOf(this string s, string marks) { int b = s.Length; while (b > 0 && marks.Contains(s[b - 1])) b--; return s[..b]; }
    /// "google maps" is "Google Maps".
    /// Without spaces at the ends, but with new lines.
    public static string TrimBlank(this string s) => TrimBy(s, c => c is not ('\n' or '\r') && char.IsWhiteSpace(c));
    public static string Titled(this string s) => CultureInfo.InvariantCulture.TextInfo.ToTitleCase(s.ToLowerInvariant());
    public static string Joined(this IEnumerable<string> s, string by = "") => string.Join(by, s);
    public static string[] SplitBy(this string s, Func<char, bool> f) {
        var o = new List<string>(); int from = -1;
        for (int i = 0; i <= s.Length; i++) {
            if (i < s.Length && !f(s[i])) { if (from < 0) from = i; continue; }
            if (from >= 0) { o.Add(s[from..i]); from = -1; }
        }
        return o.ToArray();
    }
    /// How many letters someone would count. An emoji is one.
    public static int Letters(this string s) => new StringInfo(s).LengthInTextElements;
    public static bool HasUpper(this string s) => s.Any(char.IsUpper);
    public static string[] Parts(this Match m) { var o = new string[m.Groups.Count]; for (int i = 0; i < o.Length; i++) o[i] = m.Groups[i].Success ? m.Groups[i].Value : ""; return o; }
}

public static class Phrase {
    public static List<string> Words(string s) => new(s.SplitBy(char.IsWhiteSpace));

    /// Only letters and digits, lowercased, for comparing words.
    public static string Bare(string s) {
        var o = new StringBuilder();
        foreach (var r in s.ToLowerInvariant().EnumerateRunes()) if (Rune.GetUnicodeCategory(r) is <= UnicodeCategory.OtherNumber) o.Append(r.ToString());
        return o.ToString();
    }

    /// Everything after the first `count` words, with its spacing.
    public static string Dropping(int count, string s) {
        int left = count; bool inWord = false;
        for (int i = 0; i < s.Length; i++) {
            if (char.IsWhiteSpace(s[i])) { inWord = false; continue; }
            if (!inWord) { if (left == 0) return s[i..]; left--; inWord = true; }
        }
        return "";
    }

    public static string Join(string a, string b) => a.Length == 0 || b.Length == 0 ? a + b : char.IsWhiteSpace(a[^1]) || ",.!?;:)".Contains(b[0]) ? a + b : a + " " + b;

    public static string Replace(string pattern, string s, Func<string[], string?> make, bool ignoresCase = true) {
        StringBuilder? o = null; int at = 0;
        foreach (Match m in Text.Rx(pattern, ignoresCase).Matches(s)) {
            if (make(m.Parts()) is not string made) continue;
            (o ??= new()).Append(s, at, m.Index - at).Append(made);
            at = m.Index + m.Length;
        }
        return o == null ? s : o.Append(s, at, s.Length - at).ToString();
    }

    public static bool Matches(string pattern, string s) => Text.Rx(pattern).IsMatch(s);

    public static int Distance(string a, string b) {
        var row = Enumerable.Range(0, b.Length + 1).ToArray();
        for (int i = 0; i < a.Length; i++) {
            int last = row[0]; row[0] = i + 1;
            for (int j = 0; j < b.Length; j++) {
                int keep = row[j + 1];
                row[j + 1] = Math.Min(Math.Min(row[j + 1] + 1, row[j] + 1), last + (a[i] == b[j] ? 0 : 1));
                last = keep;
            }
        }
        return row[b.Length];
    }
}

/// Where iMutter keeps its files. Everything stays on this PC.
public static class Paths {
    /// Checks can use other places. The real app never does.
    public static bool IsTesting;
    public static string? Pretend(string name) => IsTesting ? Environment.GetEnvironmentVariable(name) is { Length: > 0 } v ? v : null : null;
    private static string? root;
    public static string Root => root ??= Make(Pretend("IMUTTER_HOME") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "iMutter"));
    public static string Models => Make(Path.Combine(Root, "Models"));
    public static string Plugins => Make(Path.Combine(Root, "Plugins"));
    public static string Speech => Pretend("IMUTTER_SPEECH") ?? Path.Combine(Models, "Speech", "parakeet-tdt-0.6b-v2");
    public static string Voice => Path.Combine(Models, "Voice");
    public static string Language => Make(Path.Combine(Models, "Language"));
    public static string Gemma => Pretend("IMUTTER_GEMMA") ?? Path.Combine(Language, "gemma-4-E4B_q4_0-it.gguf");
    public static string Engine => Pretend("IMUTTER_ENGINE") ?? Path.Combine(Models, "Engine");
    public static string History => Path.Combine(Root, "history.json");
    public static string Settings => Path.Combine(Root, "settings.json");
    public static string Unfinished => Path.Combine(Root, "unfinished.txt");
    public static string Mistakes => Path.Combine(Root, "mistakes.txt");
    public static string Make(string path) { try { Directory.CreateDirectory(path); } catch { } return path; }

    /// Writes next to the file first, so a crash never leaves half of one.
    public static void Write(string path, string text) {
        try { var t = path + ".new"; File.WriteAllText(t, text); File.Move(t, path, true); } catch { }
    }
    public static void Delete(string path) { try { File.Delete(path); } catch { } }
}
