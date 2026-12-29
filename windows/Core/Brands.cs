using System.Text.RegularExpressions;
namespace iMutter;

/// Apps, sites, companies and games, spelled the way they spell themselves. The speech model writes "chat GPT" and "tik tok".
/// The list is in data/brands.txt, one on each line, with other ways it gets heard after "=". Spaces can be left out or put in, unless it starts with "!".
/// It's the same list as in the Mac app's Brands.swift. Only names that can't mean something else. The ones that can are in `mixed`.
public static class Brands {
    /// Names that are also everyday words. Only the words around them can tell: what makes it a name when it comes before, and after.
    private sealed record Mixed(string Name, string Kind = "", string Before = "", string After = "", string Not = "");
    private const string opens = "open(?: up)?|launch|install|download|reinstall|uninstall|delete the app|quit|restart|log(?:ged)? in ?to|sign(?:ed)? in ?to|switch to";
    private static readonly Mixed[] mixed = [
        new("Discord", Kind: "the chat app", Before: "on|in my|my|our|your|the|in the|via|through|check|join", After: "servers?|channels?|calls?|messages?|accounts?|app|bots?|nitro|groups?|chats?|links?|invites?|usernames?|profile|mods?|dms?|notifications?", Not: "between|among|in the|within|and (?:chaos|conflict|strife)"),
        new("Slack", Kind: "the work chat app", Before: "on|via|through|check", After: "channels?|messages?|app|workspaces?|huddles?|accounts?|bots?|dms?|notifications?|threads?"),
        new("Zoom", Kind: "the video call app", Before: "on|via|over", After: "calls?|meetings?|links?|accounts?|app|backgrounds?"),
        new("Teams", Before: "microsoft|on|via", After: "calls?|meetings?|app", Not: "of|that|with|who|and|in|at|for|to|from"),
        new("Signal", Kind: "the texting app", Before: "on|via", After: "app|chats?|groups?", Not: "strength|from|to|that|and"),
        new("Telegram", Kind: "the texting app", Before: "on|via", After: "app|chats?|groups?|channels?|bots?"),
        new("Messenger", Kind: "the texting app", Before: "facebook|on|via", After: "app"),
        new("Twitch", Kind: "the streaming site", Before: "on|via", After: "streams?|streamers?|chat|channels?|accounts?|app"),
        new("Steam", Kind: "the game store", Before: "on", After: "decks?|accounts?|library|sales?|games?|store|wallet|workshop", Not: "power|engines?|and|heat|cleaning"),
        new("Notion", Kind: "the notes app", Before: "on|in", After: "pages?|docs?|databases?|workspaces?|accounts?|templates?|app", Not: "of|that"),
        new("Target", Kind: "the store", Before: "at|from|to|go to|going to|went to|run to|by", After: "runs?|gift cards?|stores?|app", Not: "audience|date|practice|area|market|heart rate|weight|the|a|an|people|of|list|size|number|price"),
        new("Apple", Kind: "the company", Before: "from|at|by|for", After: "stores?|id|accounts?|intelligence|news|card|pencils?|support|silicon|vision pro|users?|products?|employees?", Not: "juice|pie|pies|sauce|cider|trees?|picking|slices?|orchards?|cake|crisp|butter|and|or|a day"),
        new("Chase", Kind: "the bank", After: "bank|accounts?|app|cards?|sapphire"),
        new("Visa", Kind: "the credit card company", After: "gift cards?|debit|credit"),
        new("Subway", Kind: "the sandwich place", Before: "at|from", After: "sandwich(?:es)?|gift cards?|subs?", Not: "stations?|stops?|cars?|lines?|trains?|tracks?|and|to|platform"),
        new("Word", Before: "microsoft", After: "docs?|documents?", Not: "of|that|for|to|from"),
        new("Excel", Kind: "the spreadsheet app", Before: "microsoft", After: "sheets?|spreadsheets?|files?|formulas?|workbooks?", Not: "at|in"),
        new("Chrome", Kind: "the browser", Before: "google|on|in", After: "extensions?|tabs?|browser|windows?", Not: "plated|finish|wheels|and|trim"),
        new("Safari", Kind: "the browser", After: "tabs?|extensions?|browser|windows?", Not: "park|in|to|trip"),
        new("Kindle", Kind: "the e-reader", Before: "my|on|amazon", After: "books?|unlimited|app|paperwhite", Not: "the|a"),
        new("Gap", Kind: "the clothes store"),
        new("Delta", Kind: "the airline"),
        new("Blender", Kind: "the 3D modeling program"),
        new("Unity", Kind: "the program for making games"),
        new("Indeed", Kind: "the job site"),
        new("Canvas", Kind: "the school website"),
        new("Amazon", Kind: "the online store"),
        new("Meta", Kind: "the company"),
        new("Threads", Kind: "the social media app"),
        new("Shell", Kind: "the gas station"),
        new("Square", Kind: "the payment company"),
        new("Stripe", Kind: "the payment company"),
        new("Oracle", Kind: "the company"),
        new("Audible", Kind: "the audiobook app"),
        new("Peacock", Kind: "the streaming service"),
        new("Discover", Kind: "the credit card company"),
        new("Southwest", Kind: "the airline"),
        new("Spirit", Kind: "the airline"),
        new("Cursor", Kind: "the coding app"),
        new("Gemini", Kind: "the AI"),
        new("Copilot", Kind: "the AI"),
        new("Perplexity", Kind: "the AI search engine"),
        new("Obsidian", Kind: "the notes app"),
        new("Sprite", Kind: "the drink"),
        new("Sonic", Kind: "the fast food place or game character"),
        new("Chipotle", Kind: "the restaurant"),
        new("Snap", Kind: "the social media app"),
        new("Alexa", Kind: "the voice assistant"),
        new("Bing", Kind: "the search engine"),
        new("Edge", Kind: "the browser"),
        new("Arc", Kind: "the browser"),
        new("Procreate", Kind: "the drawing app"),
        new("Illustrator", Kind: "the Adobe program"),
        new("Fidelity", Kind: "the investment company"),
        new("Dove", Kind: "the soap brand"),
        new("Tide", Kind: "the laundry soap"),
        new("Marvel", Kind: "the superhero company"),
        new("Prime", Kind: "the Amazon service or drink"),
        new("Ring", Kind: "the doorbell camera company"),
        new("Echo", Kind: "the Amazon speaker"),
        new("LinkedIn", Before: "on|my|your|via|update", After: "profiles?|accounts?|posts?|messages?|requests?", Not: "the|a|this|that|my|your|our"),
        new("WhatsApp", Before: "on|via|my", After: "messages?|groups?|calls?|chats?", Not: "development|design"),
        new("Best Buy", Kind: "the store", Before: "at|from|to|to the", After: "gift cards?"),
        new("Whole Foods", Kind: "the store", Before: "at|from|to|by"),
        new("FaceTime", After: "calls?|me|you|him|her|them|us|mom|dad|grandma|grandpa|link|audio", Not: "with"),
        new("Claude", Kind: "the AI", Before: "ask|asked|asking|tell|told|using|use|hey", After: "opus|sonnet|haiku"),
    ];
    /// What else each can sound like.
    private static readonly Dictionary<string, string> sounds = new() { ["Claude"] = "claude|cloud|clod|claud|clawed", ["WhatsApp"] = "what['’]s ?app|whats ?app", ["Best Buy"] = "best buy", ["Whole Foods"] = "whole foods", ["LinkedIn"] = "linked ?in", ["FaceTime"] = "face ?time" };
    private static readonly HashSet<string> needsEnd = ["Claude", "Apple", "Target", "Chrome", "Notion", "Discord", "Steam", "Kindle", "LinkedIn", "Subway"];

    private const string ends = @"(?=\s*(?:[.,!?;:…]|$)|\s+(?:and|is|was|for me|on my|on the|please|app|again|now|right now|to|then|so|but|when|while|if|or|because|about|for|with|tonight|today|tomorrow|later)\b)";
    private const string edge = @"(?<![\w@./#’'-])", stop = @"(?![\w@]|\.\w|-\w)";

    private static string[] Pieces(string name) {
        var o = new System.Text.StringBuilder(); char last = ' ';
        foreach (char c in name) { if (char.IsLower(last) && char.IsUpper(c)) o.Append(' '); o.Append(c); last = c; }
        return o.ToString().Split([' ', '-'], StringSplitOptions.RemoveEmptyEntries);
    }
    private static string Safe(string s) => Regex.Escape(s).Replace("'", "['’]");
    /// Only letters and digits, with accents gone, to look a name up by.
    private static string Key(string s) => Phrase.Bare(s.Unaccented());

    private sealed record Table(Dictionary<string, string> Names, string Pattern);
    private static Table Make(IEnumerable<string> lines) {
        var names = new Dictionary<string, string>(); var all = new List<string>();
        foreach (var line in lines) {
            var half = line.Split(" = "); bool isJoined = half[0].StartsWith('!'); var name = isJoined ? half[0][1..] : half[0];
            names[Key(name)] = name;
            all.Add(isJoined ? Safe(name) : string.Join("[ -]?", Pieces(name).Select(Safe)));
            if (half.Length > 1) foreach (var other in half[1].Split(", ")) { names[Key(other)] = name; all.Add(Safe(other)); }
        }
        // The longest first, so "YouTube Music" isn't just YouTube.
        return new(names, edge + "(?:" + string.Join("|", all.OrderByDescending(a => a.Length)) + ")" + stop);
    }
    private static readonly Table known = Make(Read());
    private static List<string> Read() { using var r = new StreamReader(Lexicon.Data("brands.txt")); return [.. r.ReadToEnd().Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)]; }

    /// Apps on this computer whose names aren't words, like OBS or Audacity.
    private static volatile Table? installed;
    private static string[] seen = [];
    public static void Add(IEnumerable<string> names) {
        var apps = names.ToArray();
        if (apps.SequenceEqual(seen)) return;
        seen = apps;
        // Three letters or less, or something in the dictionary, could be anything.
        var good = apps.Where(a => {
            var parts = Pieces(a);
            return a.Length is > 3 and < 30 && !known.Names.ContainsKey(Key(a)) && a.All(c => char.IsLetter(c) || c == ' ') && a.Any(char.IsUpper)
                && (parts.Length == 1 ? Rules.IsProper(a) : (!a.Contains(' ') && parts.All(p => p.Length > 2)) || parts.Any(p => p.Length > 3 && Rules.IsProper(p)));
        }).ToArray();
        installed = good.Length == 0 ? null : Make(good.Select(a => Pieces(a).Length > 1 && !a.Contains(' ') && !Rules.IsProper(a) ? "!" + a : a));
    }

    public static string Fix(string text) {
        var s = text;
        foreach (var t in new[] { known, installed }) if (t != null) s = Phrase.Replace(t.Pattern, s, p => t.Names.GetValueOrDefault(Key(p[0])));
        foreach (var m in mixed) {
            var word = "(" + sounds.GetValueOrDefault(m.Name, m.Name.ToLowerInvariant()) + ")"; var no = m.Not == "" ? "" : @"(?!\s+(?:" + m.Not + @")\b)";
            // "Open Discord", but not "open target dates".
            s = Phrase.Replace(@"(\b(?:" + opens + @")\s+)" + word + stop + no + ends, s, p => p[1] + m.Name);
            if (m.Before != "") s = Phrase.Replace(@"(\b(?:" + m.Before + @")\s+)" + word + stop + no + (needsEnd.Contains(m.Name) ? ends : ""), s, p => p[1] + m.Name);
            if (m.After != "") s = Phrase.Replace(edge + word + @"(\s+(?:" + m.After + @"))\b", s, p => m.Name + p[2]);
        }
        return s;
    }

    // MARK: Asking the model

    private const string mark = "[A name, or an everyday word?]\n";
    private static string Question(string heard, string name, string kind, string sentence) => mark + $"“{heard}” as in {name}, {kind}?\n" + sentence;
    private static readonly (string, string)[] shots = [.. new (string, string, string, string, string)[] {
        ("target", "Target", "the store", "I left my card at target.", "name"), ("target", "Target", "the store", "They picked the wrong target.", "word"), ("cloud", "Claude", "the AI", "I told cloud to make it shorter.", "name"), ("cloud", "Claude", "the AI", "The cloud is blocking the sun.", "word"),
        ("discord", "Discord", "the chat app", "She sent me a picture through discord.", "name"), ("discord", "Discord", "the chat app", "Money brings discord to a family.", "word"), ("apple", "Apple", "the company", "Apple is raising prices again.", "name"), ("apple", "Apple", "the company", "This apple is mushy.", "word"),
        ("cloud", "Claude", "the AI", "Keep a copy in the cloud.", "word"), ("steam", "Steam", "the game store", "My steam has two hundred games.", "name"), ("shell", "Shell", "the gas station", "The egg shell cracked.", "word"), ("subway", "Subway", "the sandwich place", "Is subway still open?", "name"), ("subway", "Subway", "the sandwich place", "The subway smells weird.", "word"), ("ring", "Ring", "the doorbell camera company", "She lost her ring.", "word"),
        ("slack", "Slack", "the work chat app", "Give me a little slack here.", "word"), ("slack", "Slack", "the work chat app", "Look at slack when you get a chance.", "name"), ("unity", "Unity", "the program for making games", "The song is about love and unity.", "word"), ("zoom", "Zoom", "the video call app", "This lens has an amazing zoom.", "word"),
        ("delta", "Delta", "the airline", "We always fly delta.", "name"), ("excel", "Excel", "the spreadsheet app", "She excels at chess, and I excel at naps.", "word"),
    }.Select(s => (Question(s.Item1, s.Item2, s.Item3, s.Item4), s.Item5))];
    private static readonly HashSet<string> theirs = ["Target", "Discord", "Claude", "Zoom"], doers = ["Chase", "Steam", "Excel", "Zoom", "Snap", "Echo", "Discover", "Signal", "Square", "Shell", "Procreate"];

    /// Names the rules weren't sure about, with where they are.
    public static List<(int At, int Length, string Name, string Kind)> Unsure(string text) {
        var o = new List<(int At, int Length, string Name, string Kind)>();
        foreach (var m in mixed) {
            if (m.Kind == "") continue;
            // "An apple" is never the company, and "the subway" is the train. But "the target near my house" is the store.
            var some = m.Name == "Zoom" ? @"(?<!\b(?:good|great|better|best|bad|optical|digital)\s)" : @"(?<!\b(?:an?|each|every|another|two|three|one|no|any|this|that|which|what|some|more|much|enough|good|great|better|best|bad)\s)";
            var mine = theirs.Contains(m.Name) ? "" : @"(?<!\b(?:the|my|your|his|her|our|their|its|these|those)\s)";
            // "They had to chase him" is something people do.
            const string does = @"(?!(?<=\b(?:to|will|can|could|would|should|gonna|let['’]s|don['’]t|didn['’]t|i|we|they|you) \w{1,12})\s+(?:me|him|her|it|them|us|you|the|an?|my|your|his|their|our|in|out|past|up|down|off|away|back)\b)";
            foreach (Match hit in Text.Rx(edge + some + mine + "(?:" + sounds.GetValueOrDefault(m.Name, m.Name.ToLowerInvariant()) + ")" + stop + (doers.Contains(m.Name) ? does : "")).Matches(text))
                if (hit.Value != m.Name) o.Add((hit.Index, hit.Length, m.Name, m.Kind));
        }
        return [.. o.OrderBy(x => x.At)];
    }

    private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, bool> answers = new();
    /// The same question gets asked again while someone goes on talking, so the answers are kept.
    private static async Task<bool> IsName(string ask, CleanRules r) {
        var key = string.Join(" ", Phrase.Words(ask).Select(w => Phrase.Bare(w.ToString())));
        if (answers.TryGetValue(key, out var known)) return known;
        try {
            bool isIt = Phrase.Bare(await Thinker.Shared.Ask([.. Cleaner.Prompt(r, shots), new("user", ask)], 4)) == "name";
            if (answers.Count > 300) answers.Clear();
            return answers[key] = isIt;
        } catch { return false; }
    }

    private const string cuts = @"[,;]\s+|\s+(?=(?:and|but|so|because|then)\s)";
    /// "I went to target yesterday" is about the store, and "we hit our target" isn't. The model reads the sentence and says which.
    public static async Task<string> Settle(string text, CleanRules r) {
        var all = Unsure(text);
        // A long text full of them isn't worth the wait.
        if (all.Count is 0 or > 6) return text;
        var made = text;
        foreach (var one in Enumerable.Reverse(all)) {
            int after = one.At + one.Length, from = Text.Rx(@"[.!?\n]\s+").Matches(text[..one.At]).LastOrDefault() is { } dot ? dot.Index + dot.Length : 0, to = text.IndexOfAny(['.', '!', '?', '\n'], after);
            to = to < 0 ? text.Length : text[to] == '\n' ? to : to + 1;
            var heard = text.Substring(one.At, one.Length);
            // "I went to target, and we hit our target" has two different ones, so each gets only its own part.
            if (Phrase.Words(text[from..to]).Count(w => Phrase.Bare(w.ToString()) == Phrase.Bare(heard)) > 1) {
                if (Text.Rx(cuts).Matches(text[from..one.At]).LastOrDefault() is { } before) from += before.Index + before.Length;
                if (Text.Rx(cuts).Match(text[after..to]) is { Success: true } next) to = after + next.Index;
            }
            if (await IsName(Question(heard.ToLowerInvariant(), one.Name, one.Kind, text[from..to]), r)) made = made[..one.At] + one.Name + made[after..];
        }
        return made;
    }
}
