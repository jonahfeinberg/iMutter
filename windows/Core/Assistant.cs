using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
namespace iMutter;

/// A phrase the person made up, and everything it does.
public sealed class Command {
    [JsonConverter(typeof(JsonStringEnumConverter<Kind>))]
    public enum Kind { App, Site, Order, File }
    public sealed class Step {
        public Guid Id { get; set; } = Guid.NewGuid();
        public Kind Kind { get; set; }
        /// Where the app or file is, a web address, or words iMutter knows.
        public string What { get; set; } = "";
    }
    public static string NameOf(Kind k) => k switch { Kind.App => "Open an app", Kind.Site => "Open a website", Kind.Order => "Say a command", _ => "Open a file" };
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Say { get; set; } = "";
    public List<Step> Steps { get; set; } = [];
    [JsonIgnore] public bool IsReady => Phrase.Bare(Say).Length > 1 && Steps.Any(s => s.What.Trim() != "");

    /// A website that can really be opened. Files and other apps' links can't.
    public static Uri? Address(string typed) {
        var s = typed.Trim();
        if (s == "" || s.Contains(' ')) return null;
        return Uri.TryCreate(s.Contains("://") ? s : "https://" + s, UriKind.Absolute, out var u) && u.Scheme is "http" or "https" && (u.Host.Contains('.') || u.Host == "localhost") ? u : null;
    }
}

/// The part of the assistant that isn't about windows and tabs.
public static partial class Orders {
    /// "Transcribe the video I'm currently watching", "get a transcript of what's on my screen".
    private static readonly string watched = Watched();
    private static string Watched() {
        const string apps = "screen|browser|tab|window|computer|mac|pc|laptop|youtube|chrome|safari|edge|firefox|quicktime";
        const string ask = "(?:transcribed?|(?:get|make|give|write)(?: me)? (?:the|a) (?:transcript|transcription|text) (?:of|from|for))";
        const string thing = @"(?:the|this|that|my)(?: \w+){0,2} (?:video|page|podcast|tab|link|clip|audio|recording|episode|movie|show|lecture|talk|lesson|reel|tiktok|stream|thing)";
        const string now = "(?: (?:right now|at the moment|currently|now))?", place = "(?: (?:on|in|up on) (?:my |the |this )?(?:" + apps + "))?";
        const string seen = "(?:i['’]?m|i am|i have|i['’]ve got|we['’]re|we are)(?: currently| just| already)?(?: (?:watching|viewing|playing|listening to|looking at|seeing|on|open|up))+";
        const string shown = "(?:(?:that|which)(?: is|['’]s) |is |['’]s )?(?:currently |already )?(?:playing|open|up|showing)";
        const string where = "(?:on|in) (?:my |the |this )?(?:" + apps + ")";
        return ask + " (?:" + thing + "(?: (?:(?:that |which )?" + seen + "|" + shown + "|" + where + "))|what(?:ever)?(?: " + seen + "| ?(?:['’]s|is) (?:" + shown + "|" + where + "))|" + thing + ")" + now + place + now;
    }

    /// Sums, timers, reminders, music, clicking, searching and the person's own commands.
    private static Order? Assist(string words, Around around, Func<string, string[]?> whole) {
        bool Is(string p) => whole(p) != null;
        if (Sum.Read(words, around.Last, around.IsLastFresh) is { } sum) return new Order.Math(sum);
        if (around.Last != null && Is("(?:type|write|put|insert|paste)(?: (?:in|out|down))? (?:the|that) (?:answer|result|number|total)(?: (?:here|in|down))?")) return new Order.TypeAnswer();
        if (Timer(words, around, whole) is { } timer) return timer;
        if (Reminder(words, around) is { } reminder) return reminder;
        foreach (var (pattern, media, isBare) in mediaWays) {
            if (!Is(pattern)) continue;
            // "Next" and "play" by themselves need something to be about.
            return isBare && (!around.HasMusic || around.HasSelection) ? null : new Order.DoMedia(media);
        }
        if ((whole("(?:set|turn|put|change|make)(?: (?:the|my))? (?:volume|sound)(?: (?:up|down))? (?:to|at) (.+?)") ?? whole(@"volume (?:to |at )?(\S+(?: percent)?)")) is { } vol) {
            var level = vol[1].Low();
            double? n = level switch { "max" or "maximum" or "full" => 100, "half" => 50, "zero" or "minimum" => 0, _ => double.TryParse(Text.Rx(@"\s*(?:%|percent)$").Replace(Sum.Digits(level), ""), System.Globalization.CultureInfo.InvariantCulture, out var d) ? d : null };
            if (n is >= 0 and <= 100) return new Order.Volume(n.Value / 100);
        }
        if (around.IsTranscribing && Is(@"(?:stop|cancel|end|quit)(?: the)? (?:transcribing(?: (?:it|this|that|the \w+))?|transcription|transcript|transcribe)")) return new Order.StopTranscribing();
        if (Is(@"(?:transcribe|get (?:me )?(?:the|a) (?:transcript|text) (?:of|from|for)) (?:this|the|that)(?: \w+)? ?(?:video|page|podcast|tab|link|clip|audio|recording)?|transcribe (?:this|it)") || Is(watched)) return new Order.Transcribe();
        if (Search(words, around, whole) is { } search) return search;
        if (!around.HasSelection && whole("(?:click|tap|press|push|select|choose)(?: on)? (?:the |that |this )?(?:button |link |tab )?(?:that says |called |labeled |named )?(.{1,60}?)") is { } m) {
            string name = m[1].Trim(), verb = words.Low();
            // "Press the issue" and "choose wisely" are just talk, so those have to name what kind of thing it is.
            if ((Phrase.Matches("^(?:click|tap)", verb) || Phrase.Matches(" (?:button|link|tab|checkbox|box|menu|icon|option)$", name) || Phrase.Matches(" (?:button|link|tab)(?: that says| called| labeled| named)? ", verb)) && !Phrase.Matches(@"^(?:i|you|we|he|she|they) \w|^(?:here|there|it|this|that|on|away|through|around|bait|below|above)$|,| and | then |\b(?:below|above|to|if|when|in my|in the)\b", name)) return new Order.Click(name);
        }
        return null;
    }

    // MARK: One click

    private static string Bared(string words) => Phrase.Replace(After + "$", Clean(words), p => p[0] == "" ? null : "");

    /// "Press liked videos", "open history", "hit add to queue": the name of something that may be on the screen. The screen decides if it's an order.
    public static (string Name, bool IsPress)? Named(string words, Around around) {
        var said = Bared(words);
        if (around.HasSelection || Phrase.Words(said).Count > 10) return null;
        var m = Text.Rx("^(?:(click|tap|press|push|hit)|select|choose|pick|open(?: up)?|go(?: over)? to|show(?: me)?|take me to|play|watch|check)(?: on)? (?:(?:the|that|this|my) )?(.{2,60})$").Match(said);
        if (!m.Success) return null;
        var name = m.Groups[2].Value.Trim();
        // Words with a "when" or a "you" in them are for somebody else.
        if (Phrase.Matches(@"[,.?!;]|\b(?:i|you|we|he|she|they|if|when|because|until|before|after|tomorrow|tonight|yesterday)\b|^(?:here|there|it|this|that|on|away|through|around|out|up|down|one)$|^(?:me|him|her|them|us)\b", name)) return null;
        return (name, m.Groups[1].Success);
    }

    /// "Like this video", "save it for later": no "press", but there's nowhere to type either, so it may be about the screen.
    public static (string Name, bool IsAction)? Wanted(string words, Around around) {
        var said = Bared(words);
        if (around.Before != null || around.IsChat || around.HasSelection || Phrase.Words(said).Count is < 1 or > 8 || Phrase.Matches(@"[,.?!;]|\b(?:i|you|we|he|she|they|if|when|because|until|before|after|and|tomorrow|tonight|yesterday)\b", said)) return null;
        return (said, Phrase.Matches(@"^(?:like|unlike|dislike|save|share|follow|open|show|hide|expand|collapse|see|view|play|watch|add|mute|unmute|make|change|switch|turn|filter|sort|zoom|star|favorite|bookmark|pin|start|stop|new|create|rotate|flip|align|insert|export|print|draw|undo|redo|swap|reverse|enable|disable|enter|exit|log in|sign in|take a)\b", said));
    }

    /// Short, and starts with what a button does. Whether there is one is for the screen to say.
    public static Press? ReadPress(string words, Around around, bool isSmallBox = false) {
        // Where something is being written, these are just words.
        if (around.IsChat || around.HasSelection || !((around.Before ?? "").Trim() == "" || isSmallBox)) return null;
        var said = Bared(words).Low(); bool isFree = around.Before == null;
        if (Phrase.Words(said).Count is < 1 or > 6 || Phrase.Matches(@"[,.?!;:]|\b(?:i|you|we|he|she|they|if|when|because|and|but|to|until|before|after|tomorrow|tonight|today|yesterday|off with|with)\b", said)) return null;
        static List<string> Rest(string s) => Phrase.Words(s).Where(w => w is not ("the" or "a" or "an" or "my" or "this" or "that" or "it" or "on" or "of" or "up" or "button" or "whole" or "one")).ToList();
        Press? Turned(string rest, bool on) { var about = Rest(rest); return about.Count == 0 ? null : new() { Said = said, About = about, Turns = on, IsFree = isFree }; }
        foreach (var (start, on) in new[] { ("turn on ", true), ("switch on ", true), ("enable ", true), ("turn off ", false), ("switch off ", false), ("disable ", false) }) if (said.StartsWith(start, StringComparison.Ordinal)) return Turned(said[start.Length..], on);
        if (Phrase.Matches("^turn (?:the |my )?.+ (?:on|off)$", said)) return Turned(Phrase.Replace("^turn | (?:on|off)$", said, _ => ""), said.EndsWith(" on", StringComparison.Ordinal));
        if (ways.Keys.Where(w => said == w || said.StartsWith(w + " ", StringComparison.Ordinal)).MaxBy(w => w.Length) is not string verb) return null;
        var rest = Rest(said[verb.Length..]);
        // One word alone could be anything, unless there's nothing to type in.
        return rest.Count == 0 && !isFree ? null : new() { Said = said, Ways = ways[verb], About = rest, IsFree = isFree };
    }

    // MARK: Own commands

    public static Command? FindCommand(string words, List<Command> all) {
        if (all.Count == 0) return null;
        static string Plain(string s) => Phrase.Bare(Sum.Digits(Phrase.Replace(@"^(?:(?:okay|ok|hey|please|it['’]?s|run|start|do|begin|time for)\b,? )+", s, _ => "")));
        var ready = all.Where(c => c.IsReady).ToList(); string said = Phrase.Bare(words), brief = Plain(words);
        return ready.FirstOrDefault(c => Phrase.Bare(c.Say) == said || (brief.Length > 1 && Plain(c.Say) == brief))
            // Heard slightly wrong.
            ?? ready.FirstOrDefault(c => { var want = Phrase.Bare(c.Say); return want.Length > 6 && want.Prefix(1) == said.Prefix(1) && Phrase.Distance(want, said) <= (want.Length > 11 ? 2 : 1); });
    }

    // MARK: Timers

    private static Order? Timer(string words, Around around, Func<string, string[]?> whole) {
        bool Is(string p) => whole(p) != null;
        var said = Sum.Digits(words);
        if (Phrase.Matches(@"\b(?:timer|alarm)\b", said) || around.HasTimer || around.HasRung) {
            if (Is(@"(?:stop|cancel|end|turn off|shut off|clear|delete|kill|dismiss|silence|get rid of)(?: (?:the|my|all|all the|all my|that|this))?(?: \w+)? (?:timers?|alarms?)")) return new Order.StopTimer();
            if (around.HasRung && Is("(?:(?:(?:ok|okay|alright|all right),? )?stop|be quiet|quiet|shut up|stop (?:it|that|ringing|beeping)|turn it off)")) return new Order.StopTimer();
            if (Is(@"(?:how (?:much|many)(?: more)? (?:time|minutes|longer)(?: is| are| do i have)?(?: left| remaining)?(?: (?:on|in|for) (?:the|my)(?: \w+)? timer)?|how much longer|how long(?: is)? left(?: on (?:the|my) timer)?|(?:check|show me|show|what['’]?s(?: left on)?|how['’]?s) (?:the|my)(?: \w+)? timer)")) return new Order.TimeLeft();
        }
        var text = said.Low(); const string time = When.Length;
        if (!Phrase.Matches(@"\b(?:timer|alarm|wake me)\b", text)) return null;
        bool Fits(string pattern) => Text.Rx("^(?:" + pattern + ")(?:,? (?:please|now|for me|thanks|thank you))*$", false).IsMatch(text);
        const string start = "(?:(?:set|start|make|create|add|put on|give me|do|i need)(?: up)? )?(?:(?:a|an|another|my|the) )?";
        // Counted groups inside `length` move around, so the pieces are cut out by hand.
        if (Fits(start + "(?:[a-z]+ )?timer,? (?:for|of|to)? ?" + time + "(?: (?:for|called|named|to) .{2,40})?") || Fits(start + time + "(?: long)? (?:[a-z]+ )?timer(?: (?:for|called|named|to) .{2,40})?")) {
            var hit = Text.Rx(time, false).Match(text);
            if (!hit.Success || When.Seconds(hit.Value) is not double seconds) return null;
            var label = "";
            var kind = Text.Rx("(?<=[ ^])[a-z]+(?= timer)", false).Match(text);
            if (kind.Success && kind.Value is not ("a" or "an" or "another" or "my" or "the" or "minute" or "minutes" or "hour" or "hours" or "second" or "seconds" or "long" or "half" or "quarter" or "new" or "quick")) label = kind.Value;
            var end = Text.Rx("(?:for|called|named|to) (?:the |my )?(.+)$", false).Match(text[(hit.Index + hit.Length)..]);
            if (end.Success) label = Phrase.Replace("^(?:for|called|named|to) (?:the |my )?|(?:,? (?:please|me|now|thanks))+$", end.Value, _ => "");
            return new Order.Timer(seconds, label.UpFirst());
        }
        if (Fits("(?:(?:set|make|create|add) )?(?:(?:a|an|my|the) )?alarm (?:for|at|to) .{1,40}|wake me(?: up)? (?:at|in|tomorrow) ?.{0,40}") && When.Find(text.Replace("alarm for", "alarm at") + (text.StartsWith("wake", StringComparison.Ordinal) && !Phrase.Matches(@"\b[ap]\.?m\b|\b(?:morning|afternoon|evening|noon|night|in)\b", text) ? " in the morning" : ""), around.Now) is { HasTime: true } found) {
            double left = (found.Date - around.Now).TotalSeconds;
            return left > 0 ? new Order.Timer(left, "Alarm") : null;
        }
        return null;
    }

    // MARK: Reminders

    private static Order? Reminder(string words, Around around) {
        var start = Text.Rx(@"^(?:remind me|(?:set|make|create|add)(?: up)? (?:a |me a |another )?reminder|don['’]t let me forget)\b,? ?").Match(words);
        if (!start.Success) return null;
        var rest = words[start.Length..]; var found = When.Find(rest, around.Now);
        // "Remind me who that is" is a question for somebody.
        if (rest != "" && !Phrase.Matches(@"^(?:to|about|that|for|at|in|on|by|tomorrow|tonight|today|this|next|later)\b", rest) && !Phrase.Matches("^(?:sun|mon|tues|wednes|thurs|fri|satur)day", rest)) return null;
        // In a chat, "remind me to bring your jacket" is for the other person. With a time, it's more likely for iMutter.
        if (around.IsChat && found == null) return null;
        if (found is { HasTime: true } && found.Date <= around.Now) return null;
        var about = Phrase.Replace("^(?:(?:,|to|about|that|for|and) )+|(?:,? (?:please|thanks|thank you|at|on|by))+$", found?.Rest ?? rest, _ => "").Trim(' ', '\t', ',', '.');
        if (about.Low() is "to" or "about" or "that" or "for" or "in" or "at" or "on") about = "";
        return new Order.Remind(about.UpFirst(), found?.Date, found?.HasTime ?? false);
    }

    // MARK: Searching

    private static Order? Search(string words, Around around, Func<string, string[]?> whole) {
        static Order Made(string what, string? on) => new Order.Search(Phrase.Replace("^(?:for|up) |(?:,? (?:please|for me|thanks|thank you|real quick))+$|^(?:the )?(?:words?|phrase) ", what, _ => "").TrimBy(c => char.IsWhiteSpace(c) || (char.IsPunctuation(c) && !"()#$%&'’".Contains(c))), on);
        const string go = "(?:search(?: up| on| in| through)?|look on|look up on|look through|look in|check)";
        // "Search YouTube for cats", "search the web".
        if (whole(go + " (" + Sites.Names + ")(?:,? (?:for|to find) (.+)|(?: for)?)") is { } a && Sites.Searchable(a[1]) is string on && (a[2] != "" || Phrase.Matches("^search", words))) return Made(a[2], on);
        // "Look up whales on Wikipedia", "play Thriller on Spotify".
        if (whole("(?:search(?: up)?(?: for)?|look(?: up| for)|find(?: me)?|google|play)(?: up)? (.+?) (?:on|in|using|with) (" + Sites.Names + ")") is { } b && Sites.Searchable(b[2]) is string there) return Made(b[1], there);
        if (whole("(?:search|look)(?: up)?(?: for)? (.+?) online") is { } c) return Made(c[1], "google");
        // Without a place, it depends on where they are: in a message these are just words.
        if (!around.WantsSearch) return null;
        if (whole("search(?: for| up)?|look up|google") != null) return new Order.Search("", null);
        if (whole("(?:search(?: up)?(?: for)?|look up) (.+)") is { } d && !Phrase.Matches(@"^(?:party|engine|bar|history|results?|box|at|to the|and rescue|it$|this$|that$)\b", d[1])) return Made(d[1], null);
        if (whole("google (.+)") is { } e && !Phrase.Matches(@"^(?:docs?|drive|maps?|classroom|meet|sheets?|slides?|calendar|photos?|chrome|home|pixel|is|was|has|had|does|did|says?|said|and|will|can|doesn['’]t|isn['’]t|it$|that$|this$)\b", e[1])) return Made(e[1], "google");
        return null;
    }

    // MARK: Waiting for the rest

    /// How long to stay quiet before it's clear that nothing more is coming.
    public static double Patience(List<Order> orders) => orders.LastOrDefault() switch {
        Order.Remind r => r.At == null ? 2.2 : 1.3,
        Order.Search s => s.What == "" ? double.PositiveInfinity : 1.4,
        Order.Type => 1.4,
        // "Start the timer" may go on with "for five minutes".
        Order.DoPress => 1.2,
        _ => 0.8
    };

    /// The start of something for the assistant that isn't finished yet. It isn't typed in the meantime.
    public static bool IsBeginning(string said) {
        var words = Clean(said);
        if (Phrase.Matches(@"^(?:(?:set|start) (?:a|an|another|my)(?: \w+){0,2} (?:timer|alarm)|remind me(?: to| about| in| at)?|(?:set|make|add) a reminder|calculate)\b[^.?!]{0,30}$", words)) return true;
        return Phrase.Matches(@"^(?:what['’]?s|what is|what was|how much is)\b.*\b(?:plus|minus|times|divided|divided by|of|squared|the square root)$", words) && Phrase.Matches(@"\d|\b(?:that|one|two|three|four|five|six|seven|eight|nine|ten)\b", words);
    }
}
