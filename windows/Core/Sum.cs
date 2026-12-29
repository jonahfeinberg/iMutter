using System.Globalization;
using System.Text;
namespace iMutter;

/// Small sums said out loud: "what's 1 plus 1", then "what was that plus 22".
public static class Sum {
    /// `Asked` is the sum, written the way it was understood.
    public sealed record Answer(string Asked, double Value, bool IsMoney = false, bool IsPercent = false) {
        public string Text => !double.IsFinite(Value) ? "You can’t divide by zero." : IsMoney ? (Value < 0 ? "−" : "") + "$" + Write(Math.Abs(Value), true) : Write(Value) + (IsPercent ? "%" : "");
    }

    // MARK: Numbers in words

    private static readonly Dictionary<string, double> ones = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".Split(' ').Select((w, i) => (w, i)).ToDictionary(p => p.w, p => (double)p.i);
    private static readonly Dictionary<string, double> tens = new() { ["twenty"] = 20, ["thirty"] = 30, ["forty"] = 40, ["fourty"] = 40, ["fifty"] = 50, ["sixty"] = 60, ["seventy"] = 70, ["eighty"] = 80, ["ninety"] = 90 };
    private static readonly Dictionary<string, double> scales = new() { ["hundred"] = 100, ["thousand"] = 1000, ["million"] = 1e6, ["billion"] = 1e9, ["trillion"] = 1e12 };
    private static double? Parse(string s) => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var n) ? n : null;

    /// "Twenty five minutes" becomes "25 minutes". Everything else stays how it was.
    public static string Digits(string text) {
        var words = Phrase.Replace(@"\b(twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)-(one|two|three|four|five|six|seven|eight|nine)\b", text, p => p[1] + " " + p[2]).Split(' ');
        List<string> o = []; int i = 0;
        static string Bare(string s) => s.Low().TrimPunct();
        static double? Number(string s) => s.Any(char.IsNumber) ? Parse(s.Replace(",", "")) : null;
        static string End(string s) => s[s.TrimEndPunct()..];
        while (i < words.Length) {
            double total = 0, part = 0; int at = i; bool saw = false; string last = "", end = "";
            // What kind of word came before decides what can follow: "twenty five" is one number, "five twenty" is two.
            double room = double.PositiveInfinity;
            while (at < words.Length) {
                string w = Bare(words[at]), next = at + 1 < words.Length ? Bare(words[at + 1]) : "";
                if (ones.TryGetValue(w, out var n) && n < room && !(n == 0 && saw)) { part += n; room = 0; saw = true; }
                else if (tens.TryGetValue(w, out n) && room > 99) { part += n; room = 10; saw = true; }
                else if (!saw && Number(w) is double d && scales.ContainsKey(next)) { part = d; room = 0; saw = true; }
                else if (scales.TryGetValue(w, out n) && (saw || last is "a" or "one")) {
                    if (n == 100) { part = Math.Max(part, 1) * 100; room = 100; } else { total += Math.Max(part, 1) * n; part = 0; room = double.PositiveInfinity; }
                    saw = true;
                } else if (!saw && w == "a" && scales.ContainsKey(next)) { last = "a"; at++; continue; }
                else if (saw && w == "and" && scales.ContainsKey(last) && (ones.ContainsKey(next) || tens.ContainsKey(next))) { at++; continue; }
                else break;
                last = w;
                end = End(words[at]);
                at++;
                if (end != "") break;
            }
            if (!saw) { o.Add(words[i]); i++; continue; }
            var written = Write(total + part).Replace(",", "");
            // "Three point one four."
            if (end == "" && at + 1 < words.Length && Bare(words[at]) == "point") {
                var decimals = ""; int d = at + 1;
                while (d < words.Length) {
                    var w = Bare(words[d]);
                    if (ones.TryGetValue(w, out var n) && n < 10) decimals += (int)n;
                    else if (decimals == "" && w != "" && w.All(char.IsNumber)) decimals = w;
                    else if (decimals == "" && (tens.TryGetValue(w, out n) || ones.TryGetValue(w, out n))) decimals = ((int)n).ToString();
                    else break;
                    end = End(words[d]);
                    d++;
                    if (end != "") break;
                }
                if (decimals != "") { written += "." + decimals; at = d; }
            }
            o.Add(written + end);
            i = at;
        }
        return Text.Rx(@"(\d) \.(\d)", false).Replace(Phrase.Replace(@"(?:\bpoint|(?<=\d) point) (\d+)\b", o.Joined(" "), p => "." + p[1]), "$1.$2");
    }
    private static int TrimEndPunct(this string s) { int b = s.Length; while (b > 0 && char.IsPunctuation(s[b - 1])) b--; return b; }

    public static string Write(double v, bool money = false) {
        var c = CultureInfo.InvariantCulture;
        if (v != 0 && double.IsFinite(v) && (Math.Abs(v) >= 1e15 || Math.Abs(v) < 1e-6)) {
            var parts = v.ToString("0.0000e+0", c).Split('e');
            var up = int.Parse(parts[1], c).ToString(c).Select(x => x == '-' ? '⁻' : "⁰¹²³⁴⁵⁶⁷⁸⁹"[x - '0']);
            return Write(double.Parse(parts[0], c)) + " × 10" + new string(up.ToArray());
        }
        bool isWhole = v == Math.Round(v);
        return v.ToString(money ? isWhole ? "#,##0" : "#,##0.00" : Math.Abs(v) < 0.01 ? "#,##0.########" : "#,##0.######", c).Replace('-', '−');
    }

    // MARK: Reading

    /// n: number, o: a sign, r: root, p: power, and % ( ) @ ! stand for themselves. @ is the last answer.
    private readonly record struct Token(char Kind, double N = 0, char Op = ' ');

    private const string asks = @"^(?:(?:hey|so|and|okay|ok|now|then|wait|no|well),? )*(?:(?:what(?= \d)|what(?:['’]?s| is| was| are| were| would| does| do| about| if it['’]s)(?: be)?|how much(?: is| are| would)?(?: be)?|how about|calculate|compute|solve|work out|figure out|do the math on|tell me(?: what)?|do you know what)\b(?: the answer to| the total of| the result of)?(?: is\b)? ?)+";
    private const string ends = "(?:,? (?:equals?(?: to)?|make|makes|come(?:s)? (?:out )?to|is|be|again|please|then|now|though|exactly|altogether|in total|total))+$";
    public const string That = "(?:that|it|this|the (?:last |previous )?(?:answer|result|total|number|one)|the last (?:one|thing))";
    private static readonly (string, string)[] signs = [
        (@"\b(?:plus|added to|and then add)\b", " + "), (@"\b(?:minus|subtract|less|take away)\b", " - "), (@"\b(?:multiplied by|times)\b|[×*]", " * "), (@"(?<=\d) ?x ?(?=\d)", " * "), (@"\b(?:divided by|over|divide by)\b|÷| / ", " / "),
        (@"\b(?:mod|modulo)\b", " m "), (@"\bsquare root(?: of)?|\broot of\b|√", " r "), (@"\bcube root(?: of)?", " c "), (@"\bsquared\b|²", " s "), (@"\bcubed\b|³", " u "),
        (@"\b(?:(?:raised )?to the (?:power(?: of)?)|to the)(?= -?\d)|\^", " ^ "), (@"(?<=\d)(?:st|nd|rd|th)(?: power)?\b", " "), (@"\bpercent off(?: of)?\b|% off(?: of)?\b", " o "), (@"\bper ?cent\b|%", " % "),
        (@"\b(?:tip on|tax on|of)\b", " f "), (@"\bfactorial\b", " ! "), (@"\bnegative (?=\d)", " -"), (@"\ba dozen\b|\bdozen\b", " 12 "), (@"\b" + That + @"\b", " @ "), (@"([()+!])", " $1 "), (@"\ba (?=\d)|\ban? (?=@)", " "),
    ];

    /// The sum in what was said. `last` is the answer from before, and `isFresh` means it was only just given.
    public static Answer? Read(string said, Answer? last = null, bool isFresh = false) {
        var s = Phrase.Replace(@"\s+", said.Low().Replace('’', '\''), _ => " ").TrimBy(c => char.IsWhiteSpace(c) || ".,!?".Contains(c));
        var bare = Phrase.Replace(asks, s, _ => ""); bool isAsked = bare != s;
        s = Phrase.Replace(ends, bare, _ => "").Trim();
        // "What was that again?"
        if (isAsked && last != null && Phrase.Matches("^" + That + "$", s) && Phrase.Matches(@"\bwhat was\b|\bagain\b|\banswer|\bresult|\btotal", said)) return last;
        if (s.Length >= 160 || !Phrase.Matches(@"\d|\b(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\w+teen|\w+ty|hundred|thousand|million|billion|half|third|quarter|double|triple|square|cube|halve)\b", s)) return null;
        bool money = s.Contains('$') || Phrase.Matches(@"\b(?:dollars?|bucks)\b", s);
        s = Digits(s.Replace("$", ""));
        void Swap(string pattern, string with) => s = Text.Rx(pattern, false).Replace(s, with);
        Swap(@"(?<=\d),(?=\d{3}\b)", "");
        Swap(@"\b(?:dollars?|bucks|cents)\b", "");

        // "18% of 42%" is what a microphone makes of "18 percent of 42" sometimes, and it's right in percent either way.
        if (Text.Rx(@"^(?:what is |whats )?([\d.]+)% of ([\d.]+)%$", false).Match(s) is { Success: true } both && Parse(both.Groups[1].Value) is double a && Parse(both.Groups[2].Value) is double b) return new($"{Write(a)}% of {Write(b)}%", Tidy(a * b / 100), IsPercent: true);

        // "What percent of 80 is 20", "20 is what percent of 80".
        foreach (var (pattern, whole, part) in new[] { (@"^(?:what )?(?:percent|percentage|%) of (\S+) (?:is|are) (\S+)$", 1, 2), (@"^(\S+) (?:is|out of) (?:what )?(?:percent|percentage|%) of (\S+)$", 2, 1), (@"^(\S+) out of (\S+)(?: as a| in)? (?:percent|percentage|%)$", 2, 1) }) {
            var m = Text.Rx(pattern, false).Match(Phrase.Replace("^what ", s, _ => ""));
            if (!m.Success) continue;
            double? Value(int i) { var w = m.Groups[i].Value; return Parse(w) ?? (Phrase.Matches("^" + That + "$", w) ? last?.Value : null); }
            if (Value(whole) is double w && Value(part) is double p) return new($"{Write(p)} out of {Write(w)}", Tidy(p / w * 100), IsPercent: true);
        }

        // Said as something to do.
        Swap("^the ", "");
        Swap("^(?:add|adding) (.+?) (?:to|onto) (.+)$", "$2 + $1");
        Swap("^(?:add|adding) (.+?) and (.+)$", "$1 + $2");
        Swap("^(?:add|adding) (.+)$", "that + $1");
        Swap("^(?:subtract|take away|take|deduct) (.+?) (?:from|off|away from) (.+)$", "$2 - $1");
        Swap("^(?:subtract|take away|take off|deduct) (.+)$", "that - $1");
        Swap("^(?:multiply|times) (.+?) by (.+)$", "$1 * $2");
        Swap("^(?:divide|split) (.+?) (?:by|into|between) (.+)$", "$1 / $2");
        Swap("^(?:multiply|multiplied) by (.+)$", "that * $1");
        Swap("^(?:divide|divided|split) by (.+)$", "that / $1");
        Swap("^(?:halve (.+)|cut (.+) in half)$", "( $1$2 ) / 2");
        Swap("^double (.+)$", "2 * ( $1 )");
        Swap("^triple (.+)$", "3 * ( $1 )");
        Swap("^square (?!root)(.+)$", "( $1 ) squared");
        Swap("^cube (?!root)(.+)$", "( $1 ) cubed");
        Swap(@"\b(?:sum of|total of) (\S+) and (\S+)", "$1 + $2");
        Swap(@"\bproduct of (\S+) and (\S+)", "$1 * $2");
        Swap(@"\bdifference between (\S+) and (\S+)", "$1 - $2");
        string[] nth = ["second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"];
        for (int i = 0; i < nth.Length; i++) Swap(@"\bto the " + nth[i] + @"(?: power)?\b", $"^ {i + 2}");
        Swap(@"\b(\d+) and (?:a|1) half\b", "${1}.5");
        Swap(@"\b(\d+) and (?:a|1) quarter\b", "${1}.25");
        foreach (var (names, n) in new[] { ("half|halves", 2), ("third|thirds", 3), ("quarter|quarters|fourth|fourths", 4), ("fifth|fifths", 5), ("tenth|tenths", 10) }) {
            Swap(@"\b(\d+) (?:" + names + @")\b", $"( $1 / {n} )");
            Swap(@"\b(?:a |1 )?(?:" + names + @")\b", $"( 1 / {n} )");
        }
        // Words that mean a sign.
        foreach (var (pattern, sign) in signs) Swap(pattern, sign);
        Swap(@"(?<=[\d)@%]) - ?(?=[\d(@.])", " - ");

        List<Token> tokens = [];
        foreach (var word in s.Split(' ', StringSplitOptions.RemoveEmptyEntries)) {
            switch (word) {
                case "+" or "-" or "*" or "/" or "m" or "f" or "o" or "^": tokens.Add(new('o', Op: word[0])); break;
                case "r": tokens.Add(new('r', 2)); break;
                case "c": tokens.Add(new('r', 3)); break;
                case "s": tokens.Add(new('p', 2)); break;
                case "u": tokens.Add(new('p', 3)); break;
                case "%" or "!" or "(" or ")" or "@": tokens.Add(new(word[0])); break;
                default:
                    if (!word.All(c => char.IsNumber(c) || ".-".Contains(c)) || Parse(word) is not double n) return null;
                    tokens.Add(new('n', n)); break;
            }
        }
        // "Plus 22" carries on from the last answer, for a little while.
        bool Has(char kind) => tokens.Any(t => t.Kind == kind);
        if (tokens.Count > 0 && ((tokens[0].Kind == 'o' && "+-*/^".Contains(tokens[0].Op) && !Has('@')) || tokens[0].Kind == 'p')) {
            if (last == null || !(isFresh || isAsked)) return null;
            tokens.Insert(0, new('@'));
        }
        bool carries = Has('@');
        if (carries ? last == null || !(isAsked || isFresh) : !isAsked) return null;
        if (tokens.All(t => "n@()".Contains(t.Kind))) return null;
        var reader = new Reader(tokens, last?.Value ?? 0);
        if (reader.Sum() is not double value || reader.At != tokens.Count) return null;
        return new(reader.Written(), Tidy(value), money || (carries && last?.IsMoney == true));
    }

    /// 0.1 + 0.2 is 0.3.
    private static double Tidy(double v) => v == 0 || !double.IsFinite(v) ? v : double.Parse(v.ToString("G12", CultureInfo.InvariantCulture), CultureInfo.InvariantCulture);

    private sealed class Reader(List<Token> tokens, double last) {
        public int At;
        private Token? Now => At < tokens.Count ? tokens[At] : null;
        private bool Takes(char kind) { if (Now?.Kind != kind) return false; At++; return true; }
        private bool TakesOp(char op) { if (Now is not { Kind: 'o' } t || t.Op != op) return false; At++; return true; }

        public double? Sum() {
            if (Product() is not double left) return null;
            while (true) {
                int sign = TakesOp('+') ? 1 : TakesOp('-') ? -1 : 0;
                if (sign == 0) return left;
                // "50 plus 10 percent" means 10 percent of the 50.
                int start = At;
                if (Product() is not double right) return null;
                left += tokens[At - 1].Kind == '%' && At - start == 2 ? sign * left * right : sign * right;
            }
        }
        private double? Product() {
            if (Power() is not double left) return null;
            while (true) {
                char op = Now is { Kind: 'o' } t && "*f/mo".Contains(t.Op) ? t.Op : ' ';
                if (op == ' ') return left;
                At++;
                if (Power() is not double r) return null;
                left = op switch { '/' => r == 0 ? double.NaN : left / r, 'm' => r == 0 ? double.NaN : left % r, 'o' => r * (1 - left / 100), _ => left * r };
            }
        }
        private double? Power() {
            if (One() is not double b) return null;
            return !TakesOp('^') ? b : Power() is double up ? Math.Pow(b, up) : null;
        }
        private double? One() {
            if (Now is { Kind: 'r' } root) {
                At++;
                return One() is not double x || (x < 0 && root.N != 3) ? null : root.N == 2 ? Math.Sqrt(x) : Math.Cbrt(x);
            }
            if (TakesOp('-')) return -One();
            double v;
            if (Now is { Kind: 'n' } t) { At++; v = t.N; } else if (Takes('@')) v = last; else if (Takes('(')) { if (Sum() is not double inner || !Takes(')')) return null; v = inner; } else return null;
            while (true) {
                if (Takes('%')) v /= 100;
                else if (Now is { Kind: 'p' } p) { At++; v = Math.Pow(v, p.N); }
                else if (Takes('!')) { if (!(v is >= 0 and <= 170) || v != Math.Round(v)) return null; double all = 1; for (int k = 2; k <= (int)v; k++) all *= k; v = all; }
                else return v;
            }
        }

        public string Written() {
            var o = new StringBuilder();
            bool Joins(string after) => o.Length == 0 || after.Contains(o[^1]);
            foreach (var t in tokens) switch (t.Kind) {
                case 'n': o.Append(Joins("(√^") ? "" : " ").Append(Write(t.N)); break;
                case '@': o.Append(Joins("(√") ? "" : " ").Append(Write(last)); break;
                case 'o': o.Append(t.Op switch { '^' => "^", '+' => " +", '-' => " −", '*' => " ×", '/' => " ÷", 'm' => " mod", 'f' => " of", _ => " % off" }); break;
                case 'r': o.Append(o.Length == 0 ? "" : " ").Append(t.N == 2 ? "√" : "∛"); break;
                case 'p': o.Append(t.N == 2 ? "²" : "³"); break;
                case '(': o.Append(o.Length == 0 ? "" : " ").Append('('); break;
                default: o.Append(t.Kind); break;
            }
            return o.ToString().Replace(" % off", "% off").Replace("∛ ", "∛");
        }
    }
}
