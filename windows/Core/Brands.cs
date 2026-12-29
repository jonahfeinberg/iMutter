using System.Text.RegularExpressions;
namespace iMutter;

/// Apps, sites, companies and games, spelled the way they spell themselves. The speech model writes "chat GPT" and "tik tok".
/// The list is in data/brands.txt, one on each line, with other ways it gets heard after "=". Spaces can be left out or put in, unless it starts with "!".
/// It's the same list as in the Mac app's Brands.swift. Only names that can't mean something else. The ones that can are in `mixed`.
public static class Brands {
    /// Names that are also everyday words. Only the words around them can tell: what makes it a name when it comes before, and after.
    private sealed record Mixed(string Name, string Before = "", string After = "", string Not = "");
    private const string opens = "open(?: up)?|launch|install|download|reinstall|uninstall|delete the app|quit|restart|log(?:ged)? in ?to|sign(?:ed)? in ?to|switch to";
    private static readonly Mixed[] mixed = [
        new("Discord", Before: "on|in my|my|our|your|the|in the|via|through|check|join", After: "servers?|channels?|calls?|messages?|accounts?|app|bots?|nitro|groups?|chats?|links?|invites?|usernames?|profile|mods?|dms?|notifications?", Not: "between|among|in the|within|and (?:chaos|conflict|strife)"),
        new("Slack", Before: "on|via|through|check", After: "channels?|messages?|app|workspaces?|huddles?|accounts?|bots?|dms?|notifications?|threads?"),
        new("Zoom", Before: "on|via|over", After: "calls?|meetings?|links?|accounts?|app|backgrounds?"),
        new("Teams", Before: "microsoft|on|via", After: "calls?|meetings?|app", Not: "of|that|with|who|and|in|at|for|to|from"),
        new("Signal", Before: "on|via", After: "app|chats?|groups?", Not: "strength|from|to|that|and"),
        new("Telegram", Before: "on|via", After: "app|chats?|groups?|channels?|bots?"),
        new("Messenger", Before: "facebook|on|via", After: "app"),
        new("Twitch", Before: "on|via", After: "streams?|streamers?|chat|channels?|accounts?|app"),
        new("Steam", Before: "on", After: "decks?|accounts?|library|sales?|games?|store|wallet|workshop", Not: "power|engines?|and|heat|cleaning"),
        new("Notion", Before: "on|in", After: "pages?|docs?|databases?|workspaces?|accounts?|templates?|app", Not: "of|that"),
        new("Target", Before: "at|from|to|go to|going to|went to|run to|by", After: "runs?|gift cards?|stores?|app", Not: "audience|date|practice|area|market|heart rate|weight|the|a|an|people|of|list|size|number|price"),
        new("Apple", Before: "from|at|by|for", After: "stores?|id|accounts?|intelligence|news|card|pencils?|support|silicon|vision pro|users?|products?|employees?", Not: "juice|pie|pies|sauce|cider|trees?|picking|slices?|orchards?|cake|crisp|butter|and|or|a day"),
        new("Chase", After: "bank|accounts?|app|cards?|sapphire"),
        new("Visa", After: "gift cards?|debit|credit"),
        new("Subway", Before: "at|from", After: "sandwich(?:es)?|gift cards?|subs?", Not: "stations?|stops?|cars?|lines?|trains?|tracks?|and|to|platform"),
        new("Word", Before: "microsoft", After: "docs?|documents?", Not: "of|that|for|to|from"),
        new("Excel", Before: "microsoft", After: "sheets?|spreadsheets?|files?|formulas?|workbooks?", Not: "at|in"),
        new("Chrome", Before: "google|on|in", After: "extensions?|tabs?|browser|windows?", Not: "plated|finish|wheels|and|trim"),
        new("Safari", After: "tabs?|extensions?|browser|windows?", Not: "park|in|to|trip"),
        new("Kindle", Before: "my|on|amazon", After: "books?|unlimited|app|paperwhite", Not: "the|a"),
        new("LinkedIn", Before: "on|my|your|via|update", After: "profiles?|accounts?|posts?|messages?|requests?", Not: "the|a|this|that|my|your|our"),
        new("WhatsApp", Before: "on|via|my", After: "messages?|groups?|calls?|chats?", Not: "development|design"),
        new("Best Buy", Before: "at|from|to|to the", After: "gift cards?"),
        new("Whole Foods", Before: "at|from|to|by"),
        new("FaceTime", After: "calls?|me|you|him|her|them|us|mom|dad|grandma|grandpa|link|audio", Not: "with"),
        new("Claude", Before: "ask|asked|asking|tell|told|using|use|hey", After: "opus|sonnet|haiku"),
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
}
