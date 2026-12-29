using System.Diagnostics;
using System.Globalization;
using System.Text.RegularExpressions;
using iMutter;

// The same checks the Mac version has, for everything that doesn't need Windows.
Paths.IsTesting = true;
Thinker.Talks = Environment.GetEnvironmentVariable("IMUTTER_TIMES") != null;
AppDomain.CurrentDomain.ProcessExit += (_, _) => LanguageModel.Shared.Unload();
Console.CancelKeyPress += (_, _) => LanguageModel.Shared.Unload();
int right = 0, total = 0;
void Same(string what, object? got, object? want) { total++; if (Equals(got, want)) right++; else Console.WriteLine($"WRONG {what}\n  want {want ?? "nil"}\n  got  {got ?? "nil"}"); }
IEnumerable<string[]> Lines(string path) => File.ReadLines(path).Where(l => l != "" && !l.StartsWith('#')).Select(l => l.Split('\t'));
string Squash(string s) => new(s.ToLowerInvariant().Where(c => !char.IsWhiteSpace(c) && !",.!?;:\"“”".Contains(c)).ToArray());
void Done(string name) { Console.WriteLine($"{name} {right}/{total} right;"); }

try {
    switch (args.FirstOrDefault()) {
        case "text": await TextCheck(args[1]); break;
        case "quotes": await QuotesCheck(args[1]); break;
        case "screen": await ScreenCheck(args[1]); break;
        case "brands": await BrandsCheck(args[1]); break;
        case "edit": await EditCheck(args[1]); break;
        case "orders": await OrdersCheck(args[1]); break;
        case "learn": Learn(); break;
        case "parts": Parts(); break;
        case "spoken": SpokenCheck(); break;
        case "words": while (Console.ReadLine() is string w) Console.WriteLine($"{w} {(Lexicon.IsWord(w) ? 1 : 0)} {(Lexicon.IsWord(w.UpFirst()) ? 1 : 0)}"); break;
        case "hold": HoldCheck(); break;
        case "shape": await Shape(args[1]); break;
        case "sites": await SitesCheck(args[1], args[2]); break;
        case "say": await LanguageModel.Shared.Load(); Console.WriteLine(await Cleaner.Clean(Rules.Heard(args[1], new(), new()), new())); break;
        default: Console.WriteLine("Say what to check."); break;
    }
} catch (Exception e) { Console.WriteLine("Failed: " + e); } finally { LanguageModel.Shared.Unload(); }

async Task TextCheck(string path) {
    var rules = new CleanRules(); await Cleaner.WarmUp(rules); List<double> times = [];
    foreach (var line in Lines(path)) {
        var p = line.Select(x => x.Replace("\\n", "\n")).ToArray();
        if (p.Length != 2) continue;
        var clock = Stopwatch.StartNew(); var said = Rules.Heard(p[0], new(), new()); bool used = Cleaner.NeedsModel(said, rules);
        var got = used ? await Cleaner.Clean(said, rules) : said;
        if (used) times.Add(clock.Elapsed.TotalSeconds);
        bool same = p[1].Split('|').Any(w => Squash(w) == Squash(got) && (!w.Contains('"') || Quotes.Survive(got, w)) && w.Split('\n', StringSplitOptions.RemoveEmptyEntries).Length == got.Split('\n', StringSplitOptions.RemoveEmptyEntries).Length);
        total++; if (same) right++; else Console.WriteLine($"DIFF\n  said {p[0]}\n  want {p[1]}\n  got  {got}");
    }
    times.Sort();
    Console.WriteLine($"{right}/{total} right; " + (times.Count == 0 ? "" : $"model used {times.Count} times, typical {times[times.Count / 2]:0.00} s, slowest {times[^1]:0.00} s"));
}

async Task QuotesCheck(string path) {
    var rules = new CleanRules(); await Cleaner.WarmUp(rules); var c = new Choices();
    foreach (var p in Lines(path).Where(p => p.Length >= 2)) {
        var said = Rules.Heard(p[0], c, new()); var clean = Cleaner.NeedsModel(said, rules) ? await Cleaner.Clean(said, rules) : said;
        for (int i = 1; i < Math.Min(p.Length, 3); i++) { var got = Rules.Finish(clean, c, new() { Bundle = i == 2 ? "whatsapp" : "" }).Text; total++; if (p[i].Split('|').Contains(got)) right++; else Console.WriteLine($"DIFF\n  said {p[0]}\n  want {p[i]}\n  got  {got}"); }
    }
    Done("quotes");
}

async Task ScreenCheck(string path) {
    var rules = new CleanRules(); await Cleaner.WarmUp(rules);
    foreach (var p in Lines(path).Where(p => p.Length == 3)) {
        var matcher = new SoundMatcher(Screen.Terms(p[1])); var said = matcher.Fixed(Rules.Heard(p[0], new(), new())); var maybes = matcher.Maybes(said);
        var got = Cleaner.NeedsModel(said, rules) || maybes.Count > 0 ? await Cleaner.Clean(said, rules, maybes) : said;
        total++; if (p[2].Split('|').Contains(got)) right++; else Console.WriteLine($"DIFF\n  said {p[0]}\n  want {p[2]}\n  got  {got}\n  maybe {maybes.Select(m => m.Heard + " → " + m.Word).Joined(", ")}; terms {Screen.Terms(p[1]).Joined(", ")}");
    }
    Done("screen");
}

async Task BrandsCheck(string path) {
    await LanguageModel.Shared.Load(); await Cleaner.WarmUp(new());
    foreach (var p in Lines(path)) { var got = await Brands.Settle(Brands.Fix(p[0]), new()); total++; if (p[1].Split('|').Contains(got)) right++; else Console.WriteLine($"DIFF\n  want {p[1]}\n  got  {got}"); }
    Done("brands");
}

async Task EditCheck(string path) {
    await Editor.WarmUp();
    foreach (var line in Lines(path)) {
        var p = line.Select(x => x.Replace("\\n", "\n")).ToArray();
        if (p.Length != 3) continue;
        var got = await Editor.Edit(p[0], p[1]); var low = got.ToLowerInvariant();
        var wrong = p[2].Split("; ").Where(rule => {
            var parts = rule.Split(':', 2); var value = parts.Length > 1 ? parts[1] : ""; var list = value.ToLowerInvariant().Split(',');
            return parts[0] switch {
                "is" => Squash(got) != Squash(value), "has" => !list.All(l => l.Split('|').Any(low.Contains)), "no" => list.Any(low.Contains), "shorter" => got.Length >= p[0].Length, "longer" => got.Length <= p[0].Length,
                "list" => got.Split('\n').Count(l => Phrase.Matches(@"^\s*(-|•|\d+\.) ", l)).ToString() != value, "changed" => got == p[0], _ => true
            };
        }).ToList();
        total++; if (wrong.Count == 0) right++; else Console.WriteLine($"DIFF {wrong.Joined("; ")}\n  had  {p[0]}\n  said {p[1]}\n  got  {got}");
    }
    Done("edit");
}

string Name(Order o) => o switch {
    Order.DoMove m => m.Move.ToString().LowFirst(), Order.Open a => "open " + a.App.Name, Order.Quit q => "quit " + (q.App?.Name ?? "this"), Order.Site s => "site " + s.Address, Order.Tab t => "tab " + t.About, Order.TabNumber n => $"tab #{n.Number}",
    Order.Search s => $"search {s.On ?? "here"}: {s.What}", Order.Math a => "= " + a.Answer.Text, Order.TypeAnswer => "type answer", Order.Timer t => $"timer {(int)t.Seconds}" + (t.Label == "" ? "" : " " + t.Label), Order.StopTimer => "stop timer", Order.TimeLeft => "time left",
    Order.Remind r => "remind [" + (r.At?.ToString(r.HasTime ? "ddd d HH:mm" : "ddd d", CultureInfo.InvariantCulture) ?? "whenever") + "] " + r.About, Order.DoMedia m => m.Media.ToString().LowFirst(), Order.Volume v => $"volume {(int)Math.Round(v.Level * 100)}", Order.Click c => "click " + c.Name,
    Order.Type t => "type: " + t.Words, Order.Custom c => "mine: " + c.Command.Say, Order.Transcribe => "transcribe", Order.StopTranscribing => "stop transcribing", Order.DoPress p => "press " + p.Press.Said, _ => "?"
};

async Task OrdersCheck(string path) {
    var rules = new CleanRules(); await Cleaner.WarmUp(rules); int asked = 0;
    var apps = "Google Chrome|Safari|Spotify|Notes|Messages|Mail|Music|Photos|Pages|Calendar|Home|Maps|Preview|Discord|Visual Studio Code|Xcode|System Settings|Finder|zoom.us|App Store|Canvas|Steam|1Password|Terminal|Keynote|Books|News".Split('|').Select(a => new AppRef(a, a)).ToList();
    static Command Mine(string say, Command.Kind? kind = null, string what = "") => new() { Say = say, Steps = kind is { } k ? [new() { Kind = k, What = what }] : [] };
    foreach (var p in Lines(path)) {
        if (p.Length != 3) { Console.WriteLine("BAD LINE " + p.Joined(" / ")); continue; }
        var place = p[0].Split('|', 2); bool Is(string w) => place[0].Contains(w);
        var around = new Around { Apps = apps, IsBrowser = Is("browser"), HasSelection = Is("selected"), HasDraft = Is("draft"), Before = place.Length > 1 ? place[1] : null, IsChat = Is("messages"), JustDid = Is("after"), HasMusic = Is("music"), HasTimer = Is("timer"), IsTranscribing = Is("transcribing"), HasRung = Is("rung"),
            Commands = [Mine("Homework time", Command.Kind.Site, "khanacademy.org"), Mine("Lock in", Command.Kind.Order, "full screen"), Mine("Good night", Command.Kind.Order, "pause the music"), Mine("Unfinished one")],
            // A Friday, at ten past two.
            Now = new DateTime(2027, 1, 15, 14, 10, 0) };
        // "answered 2" was a while ago, and "fresh 2" just now.
        if (Regex.Match(place[0], @"(?:answered|fresh) (-?[\d.]+)") is { Success: true } m) around = around with { Last = new("", double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture)), IsLastFresh = Is("fresh") };
        var got = "type";
        if (Is("did") && Orders.Regrets(p[1]) is { } regret) got = regret == Regret.Type ? "take back, type" : "take back";
        else if (Orders.Read(p[1], around) is { } found) got = found.Select(Name).Joined(" + ");
        else if (Orders.IsUnclear(p[1], around)) { asked++; if (await Orders.Ask(p[1], around, rules) is { } guess) got = guess.Select(Name).Joined(" + "); }
        else if (Spoken.BeforeEnter(p[1], true, true) is string kept) got = "send: " + kept;
        else if (Spoken.MaybeEnter(p[1], true, true) is { } maybe) { asked++; if (await Orders.EndsWithSending(p[1], rules)) got = "send: " + maybe.Before; }
        total++; if (got == p[2]) right++; else Console.WriteLine($"DIFF [{p[0]}] {p[1]} → {got}, wanted {p[2]}");
    }
    Console.WriteLine($"model used {asked} times"); Done("orders");
}

void Learn() {
    var text = new WritingStyle { Name = "Texting", Short = WritingStyle.Shorthand.ToDictionary(f => f.Long, f => f.Short) };
    foreach (var (said, want) in Cases.Short) Same("short: " + said, text.Apply(said, [], true).ToLowerInvariant(), want.ToLowerInvariant());
    static (WritingStyle S, List<string> Said) Fix(string old, string now, Dictionary<string, string>? brief = null, string example = WritingStyle.Sentence) { var s = new WritingStyle { Name = "Texting", Example = example, Short = brief }; return (s, s.Learn(old, now)); }
    static string Show(Dictionary<string, string>? d) => (d ?? []).Select(k => k.Key + "=" + k.Value).Joined(",");
    Same("learns bc", Show(Fix("I left because it rained.", "I left bc it rained.").S.Short), "because=bc");
    Same("learns cuz", Show(Fix("I left because it rained.", "I left cuz it rained.").S.Short), "because=cuz");
    Same("learns idk", Show(Fix("I don’t know if he is.", "idk if he is.").S.Short), "I don’t know=idk");
    Same("unlearns bc", Show(Fix("I left bc it rained.", "I left because it rained.", new() { ["because"] = "bc" }).S.Short), "");
    Same("Friday isn’t short for tomorrow", Fix("See you tomorrow.", "See you Friday.").Said.Count, 0);
    Same("a real edit", Fix("Bring the red folder.", "Bring the blue folder.").Said.Count, 0);
    Same("adding a sentence", Fix("See you soon.", "See you soon. Love you.").Said.Count, 0);
    Same("no last period", Fix("See you soon.", "See you soon").S.LastPeriod, false);
    Same("last period", Fix("see you soon", "see you soon.", null, WritingStyle.Lowercase).S.LastPeriod, true);
    Same("lowercase", Fix("See you soon.", "see you soon.").S.Capitals, false);
    Same("capitals", Fix("see you soon", "See you soon", null, WritingStyle.Lowercase).S.Capitals, true);
    Same("no apostrophes", Fix("Don’t go.", "Dont go.").S.Apostrophes, false);
    Same("apostrophes", Fix("dont go", "don’t go", null, WritingStyle.Lowercase).S.Apostrophes, true);
    Same("no commas", Fix("Well, see you.", "Well see you.").S.Commas, false);
    Same("commas", Fix("Well see you", "Well, see you", null, WritingStyle.Relaxed).S.Commas, true);
    Same("small i", Fix("Today I went.", "Today i went.").S.CapitalI, false);
    Same("capital I", Fix("today i went", "today I went", null, WritingStyle.Lowercase).S.CapitalI, true);
    Same("a change of plan isn’t a spelling", Learning.Fixes("See you Tuesday", "See you Thursday").Count, 0);
    Same("a name is", Learning.Fixes("I saw Zeez at lunch", "I saw Aziz at lunch").Select(f => f.Heard + " " + f.Meant).Joined(), "Zeez Aziz");
    static string Been(string said, string? before = null, bool knows = false) { var c = new Choices(); if (knows) c.Words.Add(new() { Word = "Ben" }); return Rules.Been(said, c, new() { Before = before }); }
    Same("been", Been("How's your day, Ben?"), "How's your day been?");
    Same("been, no comma", Been("How’s your first week Ben?"), "How’s your first week been?");
    Same("how have you been", Been("How have you, Ben?"), "How have you been?");
    foreach (var s in new[] { "How's it going, Ben?", "How's your mom, Ben?", "How's Ben's day?", "How is your day, Ben?" }) Same("Ben", Been(s), s);
    Same("writing to Ben", Been("How's your day, Ben?", "Hi Ben! "), "How's your day, Ben?");
    Same("knows a Ben", Been("How's your day, Ben?", knows: true), "How's your day, Ben?");
    static string Put(string said, string before, string after) => before + Rules.Finish(said, new(), new() { Before = before, After = after }).Text + after;
    Same("middle, before the space", Put("Really.", "I can't", " explain it. I"), "I can't really explain it. I");
    Same("middle, after the space", Put("Really.", "I can't ", "explain it."), "I can't really explain it.");
    Same("middle, a question", Put("Really?", "I can't", " explain it."), "I can't really explain it.");
    Same("middle, a name", Put("Maya.", "Tell ", "about it."), "Tell Maya about it.");
    Same("middle, before a comma", Put("Tomorrow.", "See you", ", maybe."), "See you tomorrow, maybe.");
    Same("between sentences", Put("It was fun.", "I went.", " Then I left."), "I went. It was fun. Then I left.");
    Same("at the end", Put("Really.", "I can't", ""), "I can't really.");
    Same("before a new line", Put("It was fun.", "I went.", "\nThen I left."), "I went. It was fun.\nThen I left.");
    Same("carrying on", Put(" Really.", "I can't", " explain it."), "I can't really explain it.");
    Same("I meant reaches back", Composer.ChangesEarlier("I meant really."), true);
    Same("talk keys", Shortcut.Talk.Words, "Ctrl and Windows");
    Same("letter keys", new Shortcut('D', Control: true, Alt: true).Labels.Joined("+"), "Ctrl+Alt+D");
    foreach (var (s, ok) in new[] { (new Shortcut('D'), false), (new('D', Shift: true), false), (new('C', Control: true), false), (new(0x74), true), (Shortcut.Talk, true), (Shortcut.Literal, true), (Shortcut.RightControl, true), (new(0, Control: true), false), (new(0x1B), false), (new('D', Control: true, Win: true), true), (new('L', Win: true), false), (new(0x73, Alt: true), false), (new(0x20, Control: true), true), (new(0x09, Alt: true), false) }) Same("allowed " + s, s.Problem == null, ok);
    var saved = System.Text.Json.JsonSerializer.Serialize(new Choices { BubbleSize = 55, TalkKey = new('K', Alt: true, Win: true), Look = Look.Dark }, Settings.Json);
    Same("choices survive saving", System.Text.Json.JsonSerializer.Serialize(Settings.Read(saved), Settings.Json), saved);
    var broken = Settings.Read("""{"BubbleSize":"huge","Look":"Purple","Side":"Left","Styles":null,"Words":[{"Word":"Zed"}],"New":1}""");
    Same("one bad setting doesn't take the others", $"{broken.BubbleSize} {broken.Look} {broken.Side} {broken.Styles.Count} {broken.Words[0].Word}", "40 Light Left 3 Zed");
    Same("nonsense settings", Settings.Read("nope{").BubbleSize, 40.0);
    Done("learn");
}

void Parts() {
    foreach (var (old, now, want) in Cases.Changes) Same($"changes in “{old}”", Phrases.Changes(old, now).Select(c => c.Heard + ">" + c.Meant).Joined(" | "), want);
    var known = Cases.Known.SkipLast(1).Select(k => new KnownPhrase { Heard = k.Item1, Meant = k.Item2 }).ToList();
    foreach (var (said, want) in Cases.Fix) { var once = Phrases.Fix(said, known); Same($"fix “{said}”", once, want); Same($"fix twice “{said}”", Phrases.Fix(once, known), want); }
    foreach (var (old, now, raw, want) in Cases.Remember) Same($"remembers “{old}” to “{now}”", Phrases.Changes(old, now).Any(c => Phrases.WasMisheard(c, raw == "" ? old : raw)), want);
    List<KnownPhrase> list = [];
    foreach (var (a, b) in new[] { ("x one", "y one"), ("X one", "z one"), ("z one", "X one") }) list = Phrases.Add(new() { Heard = a, Meant = b }, list);
    Same("adding", list.Select(k => k.Heard + ">" + k.Meant).Joined(" | "), "z one>X one");
    foreach (var (said, all, loose, before, want) in Cases.All) {
        if (Orders.ReadPress(said, new() { Before = before }) is not { } press) { Same($"press “{said}”", "words", want); continue; }
        var i = Clicking.Choose(press, [.. all], [.. loose]);
        Same($"press “{said}”", i is int k ? all[k].Names[0] + (want.EndsWith('0') ? $" {all[k].Frame.Y}" : "") : "nothing", want);
    }
    foreach (var (said, want) in Cases.Named) Same($"named “{said}”", Orders.Named(said, new())?.Name ?? "none", want);
    foreach (var (said, names, want) in Cases.Fits) { int got = Clicking.Fits([.. names], said.Replace(" button", "")); Same($"name “{said}” {got}", want == 70 ? got is >= 70 and < 90 : got == want, true); }
    foreach (var (said, name, role, want) in Cases.Serious) { int got = Math.Max(Clicking.Fits([name], said, role), Clicking.Fits([name], said.Replace(" video", ""), role)); Same($"“{said}” for {name} {got}", got >= 50, want); }
    foreach (var (code, want) in Cases.Hint) Same("hint", Clicking.Hint(code), want);
    foreach (var (name, want) in Cases.Tidy) Same("tidy", Clicking.Tidy(name), want);
    foreach (var (said, want) in Cases.Youtube) {
        var brief = Regex.Replace(said, " (?:button|tab)$", ""); var all = Cases.Tube.Select(t => Math.Max(Clicking.Fits([t], said), Clicking.Fits([t], brief))).ToList(); int top = all.Max();
        var got = top < 40 ? "none" : top < 50 ? "unsure" : Clicking.Tidy(Cases.Tube[all.IndexOf(top)]);
        Same($"YouTube “{said}” {top}", got.StartsWith(want) ? want : got, want);
    }
    foreach (var (said, all, want) in Cases.Count) Same($"count “{said}”", Clicking.Count(said) is var (n, kind) ? Clicking.Nth(n, kind, all) is int i ? all[i].Names[0] : "none" : "no count", want);
    foreach (var (names, back, want) in Cases.Step) Same("step", Clicking.Step(back, names.Select(n => new Seen([n], Role.Button)).ToList()) is int i ? names[i] : "none", want);
    foreach (var (said, before, want) in Cases.Wanted) Same($"wanted “{said}”", Orders.Wanted(said, new() { Before = before }) is { } w ? w.IsAction ? w.Name : "just a name" : "none", want);
    Same("skip the ad", Clicking.Choose(Orders.ReadPress("skip the ad", new())!, [new(["Skip"], Role.Button), new(["Skip navigation"], Role.Button)], []), 0);
    Same("press in a chat", Orders.ReadPress("start the timer", new() { IsChat = true }) == null, true);
    // Names of apps, sites and companies.
    foreach (var (said, want) in Cases.Brands) { Same("name in: " + said, Brands.Fix(said), want); Same("name twice in: " + said, Brands.Fix(Brands.Fix(said)), want); }
    Brands.Add(["Notes", "Mail", "Home", "Preview", "Audacity", "Tailscale", "Modrinth", "Font Book", "Wispr Flow", "ProtonVPN", "Toast"]);
    foreach (var (said, want) in new[] { ("open tailscale", "open Tailscale"), ("the wispr flow app", "the Wispr Flow app"), ("I took notes about toast at home.", "I took notes about toast at home."), ("open proton vpn", "open ProtonVPN"), ("use protonvpn", "use ProtonVPN") }) Same("installed: " + said, Brands.Fix(said), want);
    foreach (var (fuller, text, want) in new[] { ("Open Claude.", "Claude.", true), ("Open clod", "Claude.", true), ("Undo.", "Do.", true), ("Mm-hmm. Hello there.", "Hello there.", false), ("Yeah, open Claude.", "Open Claude.", false), ("Hello there.", "Hello there.", false), ("The big red dog ran.", "See you at eight.", false), ("Are you coming tonight?", "Coming tonight.", true) }) Same("first word of: " + fuller, LiveListener.HasFirstWord(fuller, text), want);
    foreach (var (said, want) in Cases.Docs) Same($"Google Docs “{said}”", Clicking.Decide(said, Cases.DocsHome).GetAwaiter().GetResult() is var (i, _) ? Clicking.Label(Cases.DocsHome[i]) : "none", want);
    Done("parts");
}

void SpokenCheck() {
    void Enter(string said, string? want) => Same("enter: " + said, Spoken.BeforeEnter(said, false, true), want);
    Enter("See you at six. Press enter.", "See you at six."); Enter("See you at six, press enter.", "See you at six."); Enter("Be there in five press enter", "Be there in five."); Enter("Are you coming? Hit enter.", "Are you coming?"); Enter("Press enter.", ""); Enter("Sounds good, press return", "Sounds good.");
    foreach (var talk in new[] { "To save it, press enter.", "Then you just press enter.", "Don't press enter.", "Type your name, then press enter.", "Type your password. Then press enter.", "I told you to press enter.", "If it asks, hit enter.", "Press enter to keep going.", "When you're done, press enter.", "Click the box and press enter." }) Enter(talk, null);
    var c = new Choices(); var mail = new Place { Bundle = "outlook" };
    void Finish(string s, Place place, string want) => Same("finish: " + s, Rules.Finish(s, c, place).Text, want);
    Finish("Hi Sam, are you free on Friday? I'm gonna be in town. Thanks, Maya.", mail, "Hi Sam,\n\nAre you free on Friday? I'm going to be in town.\n\nThanks,\nMaya");
    Finish("Hi Sam, are you free?", new() { Bundle = "onenote" }, "Hi Sam, are you free?");
    Finish("I gotta go. Yeah, it's kinda late.", mail, "I have to go. Yes, it's kind of late.");
    Finish("I need to add a new paragraph about dogs.", new(), "I need to add a new paragraph about dogs.");
    Finish("They have a new line of shoes.", new(), "They have a new line of shoes.");
    Finish("First part. New paragraph. Second part.", new(), "First part\n\nSecond part.");
    Finish("Please go to JonahFeinberg.com.", new(), "Please go to jonahfeinberg.com.");
    Finish("JonahFeinberg.com is mine. So is Docs.JonahFeinberg.com, and Help@LumenDesk.com.", new(), "jonahfeinberg.com is mine. So is docs.jonahfeinberg.com, and help@lumendesk.com.");
    Finish("I saw Tom. Come here. The U.S. Company won.", new(), "I saw Tom. Come here. The U.S. Company won.");
    Finish("That was so good fire emoji. See you.", new(), "That was so good 🔥 See you.");
    Finish(new SoundMatcher(["JonahFeinberg.com"]).Fixed(Rules.Heard("Please go to Jonah Feinberg dot com.", c, new())), new(), "Please go to jonahfeinberg.com.");
    Finish("Hi Sam, are you free?", mail with { Box = Box.Search }, "Hi Sam, are you free?");
    c.Styles[2].Tone = Tone.Relaxed;
    Finish("I am here and I do not mind. Yes, it is.", new(), "I'm here and I don't mind. Yes, it is.");
    Done("spoken");
}

void HoldCheck() {
    // Plays keys like "ctrl+ .1 win+ 1 win- ctrl-" and writes down everything that happens.
    string Play(string keys, Shortcut? talk = null, Shortcut? literal = null, bool active = false, bool records = false) {
        var h = new Hold(); List<string> log = []; double now = 10; HashSet<int> real = []; bool isActive = active;
        h.Keys = () => (talk ?? Shortcut.Talk, literal ?? Shortcut.Literal); h.IsReallyDown = real.Contains;
        h.OnStart = l => { isActive = true; log.Add(l ? "start literal" : "start"); }; h.OnStop = () => { isActive = false; log.Add("stop"); }; h.OnTap = () => log.Add("tap"); h.OnAbort = () => { isActive = false; log.Add("abort"); };
        h.OnHandsFree = () => log.Add("free"); h.OnLiteral = () => log.Add("literal"); h.OnDisturb = () => log.Add("disturb"); h.OnEscape = () => { if (!isActive) return false; isActive = false; log.Add("cancel"); return true; };
        if (records) h.Recorder = s => log.Add(s.Labels.Joined("+"));
        var names = new Dictionary<string, int> { ["ctrl"] = 0xA2, ["rctrl"] = 0xA3, ["alt"] = 0xA4, ["shift"] = 0xA0, ["win"] = 0x5B, ["esc"] = 0x1B, ["left"] = 0x25, ["space"] = 0x20, ["f8"] = 0x77 };
        foreach (var step in keys.Split(' ')) {
            if (step == "lost") { h.Forget(); continue; }
            if (double.TryParse(step, CultureInfo.InvariantCulture, out var wait)) { now += wait; continue; }
            var name = step[..^1]; int key = names.TryGetValue(name, out var k) ? k : name.ToUpperInvariant()[0]; bool isDown = step[^1] == '+'; now += 0.01;
            var v = h.Handle(key, isDown, now);
            if (!v.Swallow) { if (isDown) real.Add(key); else real.Remove(key); if (!Hold.IsModifier(key) && isDown) log.Add("types " + name); }
            foreach (var s in v.Sends ?? []) { if (s.Key == Hold.Dummy) continue; if (s.Down) real.Add(s.Key); else real.Remove(s.Key); if (!Hold.IsModifier(s.Key) && s.Down) log.Add("types " + name); }
        }
        // Nothing may be left hanging that nobody holds.
        if (real.Count > 0) log.Add("STUCK " + real.Select(r => r.ToString("X")).Joined(","));
        return log.Joined(", ");
    }
    void Keys(string keys, string want, Shortcut? talk = null, Shortcut? literal = null, bool active = false, bool records = false) => Same("keys: " + keys, Play(keys, talk, literal, active, records), want);
    Keys("ctrl+ win+ 1 win- ctrl-", "start, stop"); Keys("win+ ctrl+ 1 ctrl- win-", "start, stop"); Keys("ctrl+ win+ 1 ctrl- 1 win-", "start, stop");
    Keys("ctrl+ win+ win- ctrl-", "start, tap"); Keys("ctrl+ win+ win- ctrl- .1 ctrl+ win+ win- ctrl- 2 ctrl+ win+ win- ctrl-", "start, tap, free, stop"); Keys("ctrl+ win+ win- win+ win- ctrl- 2 ctrl+ win+ win- ctrl-", "start, tap, free, stop");
    Keys("ctrl+ win+ win- ctrl- 1 ctrl+ win+ 1 win- ctrl-", "start, tap, start, stop");
    Keys("ctrl+ win+ .1 left+ left- win- ctrl-", "start, abort, types left"); Keys("ctrl+ win+ .1 left+ left- left+ left- win- ctrl- 1 ctrl+ win+ 1 win- ctrl-", "start, abort, types left, types left, start, stop".Replace("types left, types left", "types left, disturb, types left"));
    Keys("ctrl+ win+ 1 a+ a- win- ctrl-", "start, disturb, types a, stop"); Keys("ctrl+ win+ 1 esc+ esc- win- ctrl-", "start, cancel"); Keys("esc+ esc-", "disturb, types esc"); Keys("esc+ esc-", "cancel", active: true);
    Keys("ctrl+ shift+ win+ 1 win- shift- ctrl-", "start literal, stop"); Keys("ctrl+ win+ .2 shift+ 1 shift- win- ctrl-", "start, literal, stop"); Keys("ctrl+ c+ c- ctrl-", "disturb, types c"); Keys("win+ win-", ""); Keys("shift+ a+ a- shift-", "disturb, types a");
    Keys("win+ l+ lost ctrl+ ctrl- win- l-", "disturb, types l"); Keys("ctrl+ win+ ctrl+ win+ win+ 1 win- ctrl-", "start, stop");
    Keys("a+ ctrl+ win+ 1 win- ctrl- a-", "disturb, types a"); Keys("ctrl+ alt+ win+ 1 win- alt- ctrl-", "");
    Keys("rctrl+ 1 rctrl-", "start, stop", Shortcut.RightControl); Keys("rctrl+ c+ c- rctrl-", "start, disturb, types c, tap", Shortcut.RightControl); Keys("ctrl+ c+ c- ctrl-", "disturb, types c", Shortcut.RightControl);
    Keys("f8+ f8+ f8+ 1 f8-", "start, stop", new(0x77)); Keys("ctrl+ space+ 1 space- ctrl-", "start, stop", new(0x20, Control: true)); Keys("ctrl+ space+ 1 ctrl- space-", "start, stop", new(0x20, Control: true)); Keys("space+ space-", "disturb, types space", new(0x20, Control: true));
    Keys("ctrl+ win+ win- ctrl-", "Ctrl+Windows", records: true); Keys("ctrl+ alt+ d+ d- alt- ctrl-", "Ctrl+Alt+D", records: true); Keys("rctrl+ rctrl- 1 f8+ f8-", "Right Ctrl, F8", records: true); Keys("a+ a-", "A", records: true); Keys("ctrl+ ctrl-", "Ctrl", records: true);
    // A thousand random minutes on the keyboard: nothing may hang, and every start needs an end.
    var random = new Random(7); string[] all = ["ctrl", "win", "shift", "alt", "a", "left", "esc", "space"];
    for (int i = 0; i < 4000; i++) {
        List<string> steps = []; HashSet<string> on = [];
        for (int n = 0; n < 14; n++) { var k = all[random.Next(random.Next(2) == 0 ? 2 : all.Length)]; steps.Add(k + (on.Add(k) ? "+" : on.Remove(k) ? "-" : "")); if (random.Next(3) == 0) steps.Add(random.Next(2) == 0 ? ".1" : ".7"); }
        steps.AddRange(on.Select(k => k + "-"));
        var log = Play(steps.Joined(" ")); if (log.Contains("STUCK")) { Same("random: " + steps.Joined(" "), log, "nothing stuck"); break; }
    }
    total++; right++;
    Done("hold");
}

async Task Shape(string path) {
    var rules = new CleanRules(); await Cleaner.WarmUp(rules);
    foreach (var line in File.ReadLines(path).Where(l => l != "")) { bool big = Cleaner.Splits(line) != null; Console.WriteLine(big ? "PARAGRAPHS " + (await Cleaner.Paragraphs(line, rules)).Replace("\n\n", "\n   ¶ ") : "FORMAL " + line + "\n   → " + await Cleaner.Formal(line, rules)); }
}

// Real pages, saved as lists of what's on them.
async Task SitesCheck(string folder, string cases) { await Task.CompletedTask; Console.WriteLine($"not yet {folder} {cases}"); }
