using System.Text.RegularExpressions;
namespace iMutter;

public enum Format { Rich, Markdown, Plain }
public enum Box { Text, Search, Address, Email }

/// Where the words are going.
public sealed record Place {
    /// The program's file name, lowercase and without ".exe".
    public string Bundle { get; set; } = "";
    public string AppName { get; set; } = "";
    /// Text just before the cursor. Nil when the app doesn't say.
    public string? Before { get; set; }
    /// Text just after the cursor.
    public string? After { get; set; }
    public List<string> NearbyNames { get; set; } = [];
    /// The website, for browsers.
    public string Site { get; set; } = "";
    public Box Box { get; set; } = Box.Text;

    public static readonly HashSet<string> CodeApps = ["code", "code - insiders", "cursor", "windsurf", "zed", "sublime_text", "devenv", "idea64", "pycharm64", "webstorm64", "rider64", "clion64", "studio64", "notepad++", "nvim-qt"];
    public static readonly HashSet<string> Terminals = ["windowsterminal", "cmd", "powershell", "pwsh", "conhost", "openconsole", "wezterm-gui", "alacritty", "warp", "mintty", "tabby"];
    public static readonly HashSet<string> Mail = ["outlook", "olk", "hxoutlook", "thunderbird"];
    public bool IsCode => CodeApps.Contains(Bundle) || IsTerminal || IsOn("replit.com", "github.dev", "vscode.dev", "leetcode.com", "codesandbox.io", "stackblitz.com", "colab.research.google.com", "codepen.io");
    private bool IsOn(params string[] sites) => Site != "" && sites.Any(s => Site == s || Site.EndsWith("." + s, StringComparison.Ordinal));
    /// Where people text or write email in a browser.
    public bool IsChatSite => IsOn("discord.com", "web.whatsapp.com", "messenger.com", "instagram.com", "messages.google.com", "web.telegram.org", "web.snapchat.com", "x.com", "twitter.com", "threads.net", "threads.com");
    public bool IsMailSite => IsOn("mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.yahoo.com", "mail.proton.me", "icloud.com");
    public bool IsTerminal => Terminals.Contains(Bundle);
    public Format Format {
        get {
            if (Bundle is "discord" or "obsidian" or "slack" or "claude" or "chatgpt" || IsOn("discord.com", "github.com", "claude.ai", "chatgpt.com", "app.slack.com", "reddit.com", "gemini.google.com", "stackoverflow.com")) return Format.Markdown;
            return Bundle is "winword" or "outlook" or "olk" or "onenote" or "wordpad" ? Format.Rich : Format.Plain;
        }
    }
}

/// Everything that can be done without the language model.
public static class Rules {
    public sealed class Result {
        public string Text = "";
        /// Pieces to make bold afterwards, in apps that can.
        public List<string> Bold = [];
        public bool WantedBold;
        /// The first [blank] of a snippet, to select afterwards.
        public string? Blank;
    }

    /// Turns cleaned words into exactly what goes into the app.
    public static Result Finish(string text, Choices c, Place place, string? clipboard = null, bool isFinal = true, bool literal = false) {
        var s = FixNames(text, c, place); var known = c.Words.Select(w => w.Word).ToHashSet();
        if (!literal) {
            s = Quotes.Settle(Quotes.Write(s));
            // The screen may show an address with capitals, but nobody types it that way.
            s = Small(s, known);
            s = Snippets(s, c);
            s = Emoji(s);
            // No period after an emoji.
            s = Phrase.Replace(@"((?:\uD83C[\uDF00-\uDFFF]|\uD83D[\uDC00-\uDFFF]|\uD83E[\uDC00-\uDEFF]|[\u2600-\u27BF])\uFE0F?)\.(?=\s|$)", s, p => p[1]);
            if (clipboard != null) s = Phrase.Replace(@"\b(paste|insert) (my |the )?clipboard( here)?\b", s, _ => clipboard);
            s = Phrase.Replace(@"[,.]?(?:\s+|^)" + Spoken.About + @"\bnew paragraph\b(?! (?:about|for|on|that|with)\b)[,.]?\s*", s, _ => "\n\n");
            s = Phrase.Replace(@"[,.]?(?:\s+|^)" + Spoken.About + @"\bnew ?line\b(?! of\b)[,.]?\s*", s, _ => "\n");
        }
        var result = new Result();
        s = Phrase.Replace(@"\*\*(.+?)\*\*", s, p => {
            result.WantedBold = true;
            if (place.Format == Format.Rich) result.Bold.Add(p[1]);
            return place.Format == Format.Markdown ? p[0] : p[1];
        });
        if (!literal) {
            if (isFinal && IsLetter(place, c)) s = Spoken.Letter(s);
            s = Style(s, c, place, isFinal);
        }
        if (place.IsTerminal) s = s.Replace("\n", " ");
        if (!literal && isFinal) s = Boxed(s, place);
        result.Text = Continuing(s, c, place);
        var blank = Text.Rx(@"\[[^\]\n]+\]").Match(result.Text);
        if (blank.Success && c.Snippets.Any(x => x.Get.Contains(blank.Value))) result.Blank = blank.Value;
        return result;
    }

    public static WritingStyle? StyleFor(Place place, Choices c) {
        var name = c.StyleForApp.TryGetValue(place.Bundle, out var own) ? own : place.IsChatSite ? "Texting" : place.IsMailSite ? "Email" : c.OtherStyle;
        return c.Styles.FirstOrDefault(s => s.Name == name) ?? c.Styles.FirstOrDefault(s => s.Name == c.OtherStyle);
    }

    /// Email gets its hello and goodbye on their own lines.
    public static bool IsLetter(Place place, Choices c) => c.MakesParagraphs && place.Box == Box.Text && (Place.Mail.Contains(place.Bundle) || place.IsMailSite);

    /// Long dictations get paragraphs, except in chats, code and small boxes.
    public static bool WantsParagraphs(Place place, Choices c) => c.MakesParagraphs && place.Box == Box.Text && !place.IsCode && !place.IsChatSite && StyleFor(place, c)?.Name != "Texting";

    /// Search bars and address boxes don't want a sentence.
    private static string Boxed(string text, Place place) {
        if (place.Box == Box.Text) return text;
        var s = text.Trim();
        while (s.EndsWith('.') && !s.EndsWith("..", StringComparison.Ordinal)) s = s.DropLast();
        if (s.EndsWith(".\"", StringComparison.Ordinal)) s = s.DropLast(2) + "\"";
        // One address on its own is all lowercase.
        if ((place.Box != Box.Search || Phrase.Matches(@"^\S+\.\w{2,}$", s)) && !s.Contains(' ')) s = s.Low();
        return s;
    }

    public static string Style(string text, Choices c, Place place, bool isFinal) => StyleFor(place, c) is not { } style || text.Contains("```") ? text : style.Apply(style.Feel.Apply(text), c.Words.Select(w => w.Word).ToHashSet(), isFinal);

    /// Capital or not, space or not, so new words fit onto what is already there.
    public static string Continuing(string text, Choices c, Place place) => Starting(Ending(text, place), c, place);

    /// In the middle of a sentence, new words don't end it, and they keep a space before what follows.
    private static string Ending(string text, Place place) {
        if (place.After is not { Length: > 0 } after || after[0] is '\n' or '\r' || text == "") return text;
        var s = text.TrimEnd(' ');
        var solid = after.FirstOrDefault(x => x != ' ' && x != '\u00A0');
        if (solid != 0 && (char.IsLower(solid) || ",;:.?!)".Contains(solid))) while (s.LastChar().Is(".,?") && !s.EndsWith("..", StringComparison.Ordinal)) s = s.DropLast();
        if (s != "" && !char.IsWhiteSpace(s[^1]) && char.IsLetterOrDigit(after[0])) s += " ";
        return s;
    }

    private static string Starting(string text, Choices c, Place place) {
        // The space from last time, when this carries on from an earlier dictation.
        if (place.Before is { Length: > 0 }) text = text.TrimStart(' ');
        if (place.Before is not { Length: > 0 } before || text == "" || char.IsWhiteSpace(text[0])) return text;
        var s = text; char last = before[^1]; char? solid = before.TrimEnd().LastChar();
        if (solid is char x && last is not ('\n' or '\r') && (char.IsLetterOrDigit(x) || ",;-–—(".Contains(x)) && char.IsUpper(s[0])) {
            var word = s.PrefixWhile(l => char.IsLetter(l) || l == '\'');
            if (word is not ("I" or "I'm" or "I'll" or "I've" or "I'd") && !(word.Length > 1 && word == word.Up()) && !c.Words.Any(w => w.Word == word) && !IsName(word)) s = s.LowFirst();
        }
        if (!char.IsWhiteSpace(last) && !"([{\"“‘/@#".Contains(last) && !",.!?;:)".Contains(s[0]) && s[0] is not ('\n' or '\r')) s = " " + s;
        return s;
    }

    /// True for names like "Maya": words the dictionary doesn't know without a capital.
    public static bool IsProper(string word) => word.Length > 1 && !Lexicon.IsWord(word.Low());
    /// Not a word or a known name, with or without a capital.
    public static bool IsUnknown(string word) => IsProper(word) && !Lexicon.IsWord(word[..1].Up() + word[1..].Low());

    /// True for people and places, even ones that are also in the dictionary, like "Maya".
    public static bool IsName(string word) { var bare = Text.Rx("['’]s$").Replace(word, ""); return IsProper(bare) || Lexicon.IsNameToo(bare); }

    public static string Snippets(string text, Choices c) {
        var s = text;
        foreach (var snippet in c.Snippets.Where(x => x.Say != "").OrderByDescending(x => x.Say.Length)) {
            var say = Regex.Escape(snippet.Say);
            // A snippet that is a whole sentence also takes over its period.
            if (Phrase.Matches(@"^\W*" + say + @"\W*$", s)) return snippet.Get;
            var all = s;
            // Mid-sentence, "Running late" loses its capital.
            s = Phrase.Replace(@"\b" + say + @"\b", s, _ => Phrase.Matches(@"\w,? " + say + @"\b", all) && snippet.Get.Length > 1 && char.IsUpper(snippet.Get[0]) && char.IsLower(snippet.Get[1]) ? snippet.Get.LowFirst() : snippet.Get);
        }
        return s;
    }

    // MARK: Emoji

    private static readonly Dictionary<string, string> nicknames = new() {
        ["fire"] = "🔥", ["skull"] = "💀", ["crying laughing"] = "😂", ["laughing crying"] = "😂", ["laughing"] = "😂", ["crying"] = "😭", ["sobbing"] = "😭", ["heart"] = "❤️", ["red heart"] = "❤️",
        ["thumbs up"] = "👍", ["thumbs down"] = "👎", ["party popper"] = "🎉", ["party"] = "🎉", ["melting"] = "🫠", ["melting face"] = "🫠", ["praying"] = "🙏", ["pray"] = "🙏", ["hundred"] = "💯", ["one hundred"] = "💯", ["100"] = "💯",
        ["eyes"] = "👀", ["sunglasses"] = "😎", ["cool"] = "😎", ["thinking"] = "🤔", ["shrug"] = "🤷", ["facepalm"] = "🤦", ["clap"] = "👏", ["clapping"] = "👏", ["wave"] = "👋", ["waving"] = "👋", ["smile"] = "😊", ["smiley"] = "😊", ["smiley face"] = "😊",
        ["wink"] = "😉", ["winking"] = "😉", ["angry"] = "😠", ["sad"] = "😢", ["heart eyes"] = "😍", ["kissing"] = "😘", ["rocket"] = "🚀", ["star"] = "⭐️", ["sparkles"] = "✨", ["sparkle"] = "✨", ["check mark"] = "✅", ["checkmark"] = "✅", ["x"] = "❌",
        ["salute"] = "🫡", ["saluting"] = "🫡", ["clown"] = "🤡", ["ghost"] = "👻", ["moon"] = "🌙", ["sun"] = "☀️", ["pizza"] = "🍕", ["dog"] = "🐶", ["cat"] = "🐱", ["poop"] = "💩", ["flex"] = "💪", ["muscle"] = "💪", ["handshake"] = "🤝", ["peace"] = "✌️", ["peace sign"] = "✌️", ["ok"] = "👌", ["okay"] = "👌",
        ["mind blown"] = "🤯", ["nerd"] = "🤓", ["rolling eyes"] = "🙄", ["eye roll"] = "🙄", ["upside down"] = "🙃", ["upside down smile"] = "🙃", ["side eye"] = "👀", ["sleeping"] = "😴", ["sleepy"] = "😴", ["sick"] = "🤢", ["scared"] = "😨", ["shocked"] = "😱", ["screaming"] = "😱",
    };
    private static readonly Lazy<Dictionary<string, string>> official = new(() => {
        var o = new Dictionary<string, string>();
        using var r = new StreamReader(Lexicon.Data("emoji.tsv"));
        while (r.ReadLine() is string l) { var p = l.Split('\t'); if (p.Length == 2) o[p[0]] = p[1]; }
        return o;
    });

    public static string? EmojiNamed(string name) {
        var n = name.Low().Trim(); var o = official.Value;
        return nicknames.GetValueOrDefault(n) ?? o.GetValueOrDefault(n) ?? o.GetValueOrDefault(n + " face") ?? o.GetValueOrDefault("face with " + n);
    }

    /// "fire emoji" becomes 🔥. Tries the longest name first.
    /// Before cleaning, only names of two words or more, since the model can tell what kind of "wave emoji" fits.
    public static string Emoji(string s, bool isEarly = false) => Phrase.Replace(@"((?:[\w-]+ ){0,3}[\w-]+),? emoji\b[,.]?", s, p => {
        var words = p[1].Split(' ', StringSplitOptions.RemoveEmptyEntries);
        for (int i = 0; i < words.Length; i++) {
            if (isEarly && !(i < words.Length - 1 && !(i > 0 && words[i - 1].Low() is "the" or "a" or "an" or "that" or "this"))) continue;
            if (EmojiNamed(words[i..].Joined(" ")) is string e) return words[..i].Append(e).Joined(" ");
        }
        return null;
    });

    // MARK: Names

    /// What was heard, with the things only the exact words can tell sorted out before any cleaning.
    public static string Heard(string text, Choices c, Place place, bool literal = false) {
        var s = Phrases.Fix(Brands.Fix(Been(text, c, place)), c.Phrases);
        return literal ? s : Emoji(Addresses(Spoken.Ends(Marks(s))), true);
    }

    private const string ends = "com|org|net|io|dev|edu|gov|app|co|ai|me|tv";
    /// "My site is Mr. Feinberg dot com" is mrfeinberg.com. Only for what's plainly one address.
    public static string Addresses(string text) => Small(Phrase.Replace(@"\b(mister|mr\.?|missus|mrs\.?|doctor|dr\.?) ?([\p{L}\d-]+)(?: dot |\.)(" + ends + @")\b", text, p => {
        var title = p[1].Low().Replace(".", "");
        return (title switch { "mister" => "mr", "missus" => "mrs", "doctor" => "dr", _ => title }) + (p[2] + "." + p[3]).Low();
    }));

    /// The speech model likes capitals, but websites and emails don't have them.
    public static string Small(string text, HashSet<string>? known = null) => Phrase.Replace(@"(?<![\w@.])(?:[\w+-]+(?:\.[\w+-]+)*@)?[\p{L}\d][\p{L}\d-]*(?:\.[\p{L}\d-]+)*\.(?:" + ends + @")(?![\w.]\w|\w)", text, p => known?.Contains(p[0]) == true ? null : p[0].Low());

    /// "How's your day been? Question mark." The speech model adds its own punctuation, so the spoken mark takes its place.
    public static string Marks(string text) {
        // "Put a question mark there" and "that comma" are about the mark.
        const string about = @"(?<!\b(?:a|an|the|that|this|my|your|his|her|their|our|its|no|any|every|each|another|extra|one|two|three|missing|big|giant|red|with|without|of|say|said|says|word|called|and|or|oxford)[ ,])(?<!\b(?:put|use|add|need|type|want|have|has|had|got|see|forgot|remove|delete|change|replace)[ ,])";
        const string after = @"\b(?!['’-])(?!,? (?:emoji|symbol|sign|button|key|splice)s?\b)";
        static string Named(string n) => n switch { "question mark" => "?", "exclamation point" or "exclamation mark" => "!", "comma" => ",", _ => "." };
        // "During that period" is common, so these two only count when they stand by themselves.
        const string pattern = @"(?:(^|[^\s,.?!])([\s,.?!]*)" + about + @"\b((?:question mark|exclamation (?:point|mark)|comma)(?:[\s,.?!]+(?:question mark|exclamation (?:point|mark)))*)" + after + @"|(\S)([,.?!]+\s+)(period|full stop)(?=\s*(?:[,.?!]|$)))[,.?!]*(\s*)(\p{L}?)";
        return Phrase.Replace(pattern, text, p => {
            bool isStrong = p[6] == ""; string start = isStrong ? p[1] : p[4], spaces = isStrong ? p[2] : p[5];
            var mark = Phrase.Replace(@"[\s,.?!]*\b(question mark|exclamation (?:point|mark)|comma|period|full stop)", isStrong ? p[3] : p[6], m => Named(m[1].Low()));
            if (start == "" && (mark == "," || p[8] != "")) return null;
            // A capital that was only there because of the speech model's own full stop goes away after a comma.
            var next = mark != "," ? p[8].Up() : p[8] == "I" || (!spaces.Any(x => ".?!".Contains(x)) && !p[0].Contains(". ")) ? p[8] : p[8].Low();
            return start + mark + (next == "" ? p[7] : " " + next);
        });
    }

    /// Runs on the words as heard, before any cleaning, so "I meant the name Ben" can still change it back.
    /// "How's your day, Ben?" is almost always "been", which sounds the same in an American accent. Unless there's a Ben around.
    public static string Been(string text, Choices c, Place place) {
        if (!text.Contains("Ben") || c.Words.Any(w => w.Word == "Ben") || (c.UsesNearbyText && (place.NearbyNames.Contains("Ben") || Phrase.Matches(@"\bBen\b", place.Before ?? "")))) return text;
        const string time = "day|night|morning|afternoon|evening|week|weekend|month|year|summer|winter|spring|fall|break|vacation|trip|life|school|work|class|practice|sleep";
        return Phrase.Replace(@"\b(how(?:['’]s| has) (?:(?:your|the|his|her|their|everyone['’]s) (?:\w+ )?(?:" + time + @")|everything|it|life|school|work)|how(?:['’]ve| have) (?:you|things|they|you guys|you all|y['’]all|the kids)),? Ben\b(?!['’])", text, p => p[1] + " been");
    }

    public static string FixNames(string text, Choices c, Place place) {
        var s = Phrases.Fix(Brands.Fix(text), c.Phrases);
        foreach (var known in c.Words) {
            foreach (var heard in known.HeardAs.Where(h => h != "")) s = Phrase.Replace(@"\b" + Regex.Escape(heard) + @"\b", s, _ => known.Word);
            // Same letters, wrong capitals.
            if (known.Word.HasUpper()) s = Phrase.Replace(@"\b" + Regex.Escape(known.Word) + @"\b", s, _ => known.Word);
        }
        var names = c.Words.Select(w => w.Word).Concat(c.UsesNearbyText ? place.NearbyNames : []).ToList();
        if (names.Count == 0) return s;
        return Phrase.Replace(@"\b[A-Z][a-z]{2,}\b", s, p => {
            var word = p[0];
            // Only words the dictionary doesn't know can be a misheard name.
            if (!char.IsUpper(word[0]) || names.Contains(word) || !IsProper(word)) return null;
            return names.Where(n => n.Length > 2 && Phrase.Distance(Sound(n), Sound(word)) <= (word.Length > 5 ? 1 : 0) && Phrase.Distance(n.Low(), word.Low()) <= 2).MinBy(n => Phrase.Distance(n, word));
        });
    }

    private static readonly (string, string)[] sounds = [("ph", "f"), ("ck", "k"), ("c", "k"), ("q", "k"), ("z", "s"), ("y", "i"), ("ie", "i"), ("ee", "i"), ("ea", "i"), ("ai", "a"), ("ei", "a"), ("ou", "u"), ("oo", "u"), ("h", "")];
    /// A rough spelling of how a word sounds.
    public static string Sound(string word) {
        var s = word.Low();
        foreach (var (a, b) in sounds) s = s.Replace(a, b);
        var o = new System.Text.StringBuilder();
        foreach (var x in s) if (o.Length == 0 || o[^1] != x) o.Append(x);
        return o.ToString();
    }

    /// People and places named in the text around the cursor.
    public static List<string> Names(string text) {
        HashSet<string> seen = []; List<string> found = [];
        foreach (var w in text.Suffix(6000).SplitBy(x => !char.IsLetter(x) && x != '\'')) {
            if (w.Length <= 2 || !char.IsUpper(w[0]) || !w.Skip(1).All(char.IsLower)) continue;
            if (seen.Add(w) && IsProper(w)) found.Add(w);
            if (found.Count >= 60) break;
        }
        return found;
    }
}
