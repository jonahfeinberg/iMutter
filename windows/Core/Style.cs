using System.Text.Json.Serialization;
namespace iMutter;

public enum Clock { SpacedCapital, Spaced, Joined, JoinedCapital, Dots }

/// How one kind of message is written: capitals, punctuation and times. Learned from one sentence the person retypes.
public sealed partial class WritingStyle {
    /// Has one of everything a style can change.
    public const string Sentence = "Hey Maya! I’m running late, so don’t wait for me. Can you meet at 7:30 PM instead? I think Sam’s coming too.";
    public const string Relaxed = "Hey Maya! I’m running late so don’t wait for me. Can you meet at 7:30pm instead? I think Sam’s coming too";
    public const string Lowercase = "hey maya! im running late so dont wait for me. can you meet at 7:30pm instead? i think sams coming too";

    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "";
    public string Example { get; set; } = Sentence;
    /// Short forms to use, like "bc" for "because".
    public Dictionary<string, string>? Short { get; set; }
    public Tone? Tone { get; set; }
    /// Emails are neat unless the person picked something else.
    [JsonIgnore] public Tone Feel => Tone ?? (Name == "Email" ? iMutter.Tone.Neat : iMutter.Tone.Mine);

    private string Plain => Example.Replace('’', '\'');
    private bool Has(string pattern) => Text.Rx(pattern, false).IsMatch(Plain);
    [JsonIgnore] public bool IsEmpty => Phrase.Words(Example).Count < 4;

    [JsonIgnore] public bool Capitals => IsEmpty || Example.Where(char.IsLetter).Select(char.IsUpper).FirstOrDefault();
    [JsonIgnore] public bool CapitalI => IsEmpty || !Has(@"\bi('?m)?\b");
    [JsonIgnore] public bool CapitalNames => IsEmpty || !Has(@"\b(maya|sam'?s)\b");
    [JsonIgnore] public bool Apostrophes => IsEmpty || !Has(@"(?i)\b(im|dont|sams)\b");
    [JsonIgnore] public bool Commas => IsEmpty || Has(",");
    [JsonIgnore] public bool Exclamations => IsEmpty || Has("!");
    [JsonIgnore] public bool QuestionMarks => IsEmpty || Has(@"\?");
    /// Periods between sentences.
    [JsonIgnore] public bool Periods => IsEmpty || Has(@"[a-z0-9]\.\s+\w") || !Has(@"(?i)\bme\s+can\b");
    [JsonIgnore] public bool LastPeriod => IsEmpty || Plain.Trim().LastChar().Is(".!?");
    [JsonIgnore] public Clock Clock => Has(@"\d ?p\.m") ? Clock.Dots : Has(@"\dpm") ? Clock.Joined : Has(@"\dPM") ? Clock.JoinedCapital : Has(@"\d pm") ? Clock.Spaced : Clock.SpacedCapital;

    /// Single words the person swapped for their own, like "you" for "u".
    [JsonIgnore] public Dictionary<string, string> Swaps {
        get {
            Dictionary<string, string> o = [];
            if (IsEmpty) return o;
            static List<string> List(string s) => Phrase.Words(Text.Rx(@"(\d) ?([aApP])\.?[mM]\b\.?", false).Replace(s, "$1")).Select(Phrase.Bare).ToList();
            List<string> a = List(Sentence), b = List(Example);
            if (a.Count != b.Count || a.Zip(b).Count(p => p.First != p.Second) > 5) return o;
            foreach (var (said, typed) in a.Zip(b)) if (said != typed && typed != "" && said is not ("maya" or "sams" or "730")) o[said] = typed;
            return o;
        }
    }

    /// What was learned, in words, for showing back to the person.
    [JsonIgnore] public (string, bool)[] Learned => [("Capitals", Capitals), ("Capital I", CapitalI), ("Names", CapitalNames), ("Apostrophes", Apostrophes), ("Commas", Commas), ("Exclamation marks", Exclamations), ("Question marks", QuestionMarks), ("Last period", LastPeriod)];
    [JsonIgnore] public string ClockExample => Time("7", "30", true, Clock);

    public static string Time(string hour, string minutes, bool pm, Clock clock) => (minutes == "" ? hour : hour + ":" + minutes) + clock switch {
        Clock.SpacedCapital => pm ? " PM" : " AM", Clock.Spaced => pm ? " pm" : " am", Clock.Joined => pm ? "pm" : "am", Clock.JoinedCapital => pm ? "PM" : "AM", _ => pm ? " p.m." : " a.m."
    };

    /// Matches the words however they were said or written.
    public static string Pattern(string phrase) {
        if (phrase == "what the f***") return @"\bwhat the f(?:uck\b|\*+(?!\w)|---|\b(?![*\w-]))";
        // Swears can come out spelled or starred.
        static string One(string word) => word switch {
            "f***" => @"f(?:uck|\*+|---)(?!\w)", "f***ing" => @"f(?:ucking|uckin|\*+ing|\*+|---ing)(?!\w)", "f***’s" => @"f(?:uck|\*+|---)['’]?s\b", "a**" => @"a(?:ss|\*+)(?!\w)",
            _ => System.Text.RegularExpressions.Regex.Escape(word).Replace("’", "['’]?").Replace("gonna", "(?:gonna|going to)")
        };
        var p = phrase.Split(' ').Select(One).Joined(@",?\s+");
        // "Going to the store" is a place, not "gonna". Only a verb can follow.
        if (phrase == "going to") p += @"(?=\s+(?!the\b|a\b|an\b|my\b|your\b|his\b|her\b|our\b|their\b|this\b|that\b|school\b|work\b|bed\b|church\b|(?-i:[A-Z]))\w)";
        if (phrase == "want to") p = "(?<!you )" + p;
        // "What kind of music" isn't "what kinda music". Neither is "a kind of cheese".
        if (phrase is "kind of" or "sort of") p = "(?<!what )(?<!which )(?<!this )(?<!that )(?<!any )(?<!some )(?<!a )(?<!the )" + p;
        // "Out of" and "about to" mean the same everywhere, but "you all" doesn't in "love you all the time".
        if (phrase == "you all") p += @"(?! (?:the|of|day|night|this|that)\b)";
        if (phrase == "love") p = "(?<!in )" + p;
        return @"\b" + p + @"(?!\w)(?!['’]\w)";
    }

    public static WritingStyle Friends => new() { Name = "Texting", Example = Lowercase };
    public static WritingStyle Email => new() { Name = "Email" };
    public static WritingStyle Work => new() { Name = "Everything else" };

    /// Compares what was typed with how the person fixed it, and changes the style to match.
    /// Returns what was learned, in words. Only looks and short forms count; real edits are left alone.
    public List<string> Learn(string old, string now) {
        List<string> said = [];
        static IEnumerable<string> Flat(string s) => Phrase.Words(s).Select(Phrase.Bare);
        var place = Name == "Texting" ? "when texting" : Name == "Email" ? "in emails" : "here";
        if (Flat(old).SequenceEqual(Flat(now)) && old != now) {
            string a = old.Replace('’', '\''), b = now.Replace('’', '\''); bool endsA = a.LastChar().Is(".!?"), endsB = b.LastChar().Is(".!?");
            if (a.EndsWith('.') && !endsB && LastPeriod) { Example = Example.TrimEndOf(".!? "); said.Add("no last period " + place); }
            if (!endsA && b.EndsWith('.') && !LastPeriod) { Example += "."; said.Add("a last period " + place); }
            if (a != "" && b != "" && char.ToLowerInvariant(a[0]) == char.ToLowerInvariant(b[0]) && a[0] != b[0] && !a.StartsWith("I ", StringComparison.Ordinal) && !a.StartsWith("I'", StringComparison.Ordinal)) {
                const string start = @"(^|[.!?]\s+)(\p{L})";
                if (char.IsLower(b[0]) && Capitals) { Example = Phrase.Replace(start, Example, p => p[2] == "I" ? p[0] : p[1] + p[2].Low()); said.Add("lowercase starts " + place); }
                if (char.IsUpper(b[0]) && !Capitals) { Example = Phrase.Replace(start, Example, p => p[1] + p[2].Up()); said.Add("capitals at the start " + place); }
            }
            static int Count(string s, char c) => s.Count(x => x == c);
            if (Count(a, '\'') > 0 && Count(b, '\'') == 0 && Apostrophes) { Example = Example.Replace("'", "").Replace("’", ""); said.Add("no apostrophes " + place); }
            if (Count(a, '\'') == 0 && Count(b, '\'') > 0 && !Apostrophes) {
                foreach (var (x, y) in new[] { ("im", "i’m"), ("dont", "don’t"), ("sams", "sam’s") }) Example = Phrase.Replace(@"\b" + x + @"\b", Example, p => char.IsUpper(p[0][0]) ? y.UpFirst() : y);
                said.Add("apostrophes " + place);
            }
            if (Count(a, ',') > 0 && Count(b, ',') == 0 && Commas) { Example = Example.Replace(",", ""); said.Add("no commas " + place); }
            if (Count(a, ',') == 0 && Count(b, ',') > 0 && !Commas) { Example = Phrase.Replace(@"\blate so\b", Example, p => p[0].Prefix(4) + ", so"); if (Commas) said.Add("commas " + place); }
            if ((Phrase.Words(a).Contains("I") || a.Contains("I'")) && !b.Contains('I') && CapitalI) { Example = Phrase.Replace(@"\bI\b", Example, _ => "i"); said.Add("a small i " + place); }
            if (Text.Rx(@"\bi\b", false).IsMatch(a) && Text.Rx(@"\bI\b", false).IsMatch(b) && !CapitalI) { Example = Phrase.Replace(@"\bi(?=\b|['’])", Example, _ => "I"); Example = Text.Rx(@"\bim\b", false).Replace(Example, "Im"); said.Add("a capital I " + place); }
            return said;
        }
        // One stretch of words was swapped. If one side is a short form of the other, keep it.
        List<string> x1 = Phrase.Words(old), x2 = Phrase.Words(now); int least = Math.Min(x1.Count, x2.Count);
        int head = x1.Zip(x2).TakeWhile(p => Phrase.Bare(p.First) == Phrase.Bare(p.Second)).Count(), tail = Enumerable.Reverse(x1).Zip(Enumerable.Reverse(x2)).TakeWhile(p => Phrase.Bare(p.First) == Phrase.Bare(p.Second)).Count();
        int end = Math.Min(tail, least - head);
        if (head + end >= Math.Max(x1.Count, x2.Count)) return [];
        string was = x1.GetRange(head, x1.Count - end - head).Joined(" ").TrimPunct(), got = x2.GetRange(head, x2.Count - end - head).Joined(" ").TrimPunct();
        if (was == "" || got == "") return [];
        static bool Same(string x, string y) => Phrase.Bare(x) == Phrase.Bare(y);
        static bool Fits(string l, string s) => Phrase.Matches("^" + Pattern(l) + "$", s);
        var full = Shorthand.Select(f => f.Long).FirstOrDefault(l => Fits(l, was) || Same(l, was));
        if (full != null && got.Length < was.Length && !got.Contains(' ') && LooksShort(got, full)) {
            (Short ??= [])[full] = got.Low();
            return [$"“{got.Low()}” for “{full}” " + place];
        }
        var known = Short?.Where(k => Same(k.Value, was) && (Same(k.Key, got) || Fits(k.Key, got))).Select(k => k.Key).FirstOrDefault();
        if (known != null && got.Length > was.Length) { Short!.Remove(known); return [$"“{known}” spelled out " + place]; }
        return [];
    }

    /// "bc", "cuz" and "idk" are short for something; "Friday" isn't short for "tomorrow".
    public static bool LooksShort(string brief, string full) {
        string s = Phrase.Bare(brief), l = Phrase.Bare(full), initials = Phrase.Words(full).Select(w => Phrase.Bare(w).Prefix(1)).Joined();
        if (Shorthand.Any(f => f.Long == full && f.Short == s) || s == initials) return true;
        string[] other = full switch { "because" => ["cuz", "cause", "coz", "cus", "bcuz"], "okay" => ["k", "kk"], "thanks" => ["ty", "tysm"], "probably" => ["prolly"], "tomorrow" => ["tmr", "tmmrw", "tmw"], "you" => ["ya"], "whatever" => ["wtvr", "whatev"], _ => [] };
        if (other.Contains(s)) return true;
        // Every letter appears in order in the long version.
        int at = 0;
        foreach (var c in s) { at = l.IndexOf(c, at) + 1; if (at == 0) return false; }
        return s.FirstChar() == l.FirstChar() && s.Length <= Math.Max(3, l.Length - 2);
    }

    /// Applies the style. Only looks change, plus any words the person swapped themselves.
    public string Apply(string text, HashSet<string> known, bool isFinal) {
        bool capitals = Capitals, names = CapitalNames; var clock = Clock;
        var s = Phrase.Replace(@"\b(\d{1,2})(?::(\d\d))? ?([ap])\.?m\b(\.(?=\s+[a-z]|\s*$))?", text, p => Time(p[1], p[2], p[3].Low() == "p", clock) + (p[4] != "" && clock != Clock.Dots && p[0].EndsWith('.') && text.EndsWith(p[0], StringComparison.Ordinal) ? "." : ""));
        foreach (var (from, to) in (Short ?? []).Where(k => k.Value != "").OrderByDescending(k => k.Key.Length))
            // Abbreviations like "omg" stay small in the middle, and at the start when that's the style.
            s = Phrase.Replace(Pattern(from), s, p => char.IsUpper(p[0][0]) && capitals && !(p[0] == "I" || p[0].StartsWith("I ", StringComparison.Ordinal) || p[0].StartsWith("I’", StringComparison.Ordinal) || p[0].StartsWith("I'", StringComparison.Ordinal)) ? to.UpFirst() : to);
        foreach (var (from, to) in Swaps) if (Short?.ContainsKey(from) != true) s = Phrase.Replace(@"\b" + from + @"\b(?!['’])", s, p => char.IsUpper(p[0][0]) && capitals ? to.UpFirst() : to);
        if (!capitals) s = Phrase.Replace(@"(^""?|[.!?]""?\s+""?|, ""|\n(?:- |\d+\. )?""?)(\p{L})([\p{L}'’]*)", s, p => {
            var word = p[2] + p[3];
            if (known.Contains(word) || word == "I" || word.StartsWith("I'", StringComparison.Ordinal) || word.StartsWith("I’", StringComparison.Ordinal) || (word.Length > 1 && word == word.Up())) return p[0];
            return names && Rules.IsName(word) ? p[0] : p[1] + p[2].Low() + p[3];
        });
        if (!names) s = Phrase.Replace(@"\b\p{L}[\p{L}]+\b", s, p => char.IsUpper(p[0][0]) && p[0] != p[0].Up() && !known.Contains(p[0]) && Rules.IsName(p[0]) ? p[0].Low() : null);
        if (!CapitalI) s = Phrase.Replace(@"\bI\b(?!\.)", s, _ => "i");
        if (!Apostrophes) s = Phrase.Replace(@"\b(\w+)['’](m|t|s|re|ll|ve|d)\b", s, p => p[1] + p[2]);
        if (!Commas) s = s.Replace(", ", " ");
        if (!Exclamations) s = s.Replace('!', '.');
        if (!QuestionMarks) s = Phrase.Replace(@"\?(""?(?:\s|$))", s, p => p[1]);
        if (!Periods) s = Phrase.Replace(@"(\p{L}{2,})\.(""?\s+)(?=\S)", s, p => p[1] + p[2]);
        if (isFinal && !LastPeriod && s.EndsWith('.') && !s.EndsWith("..", StringComparison.Ordinal) && !s.EndsWith(".m.", StringComparison.Ordinal)) s = s.DropLast();
        if (isFinal && !LastPeriod && s.EndsWith(".\"", StringComparison.Ordinal) && !s.EndsWith("..\"", StringComparison.Ordinal)) s = s.DropLast(2) + "\"";
        return s;
    }
}
