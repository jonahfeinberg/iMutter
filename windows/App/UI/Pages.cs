using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using static iMutter.Kit;
using static iMutter.Parts;
namespace iMutter;

/// Every page of the settings.
static class Pages {
    public static UIElement Make(string name) => name switch {
        "Talking" => Talking(), "Assistant" => Assistant(), "Transcribe" => Transcribe(), "Cleanup" => Cleanup(), "Writing style" => Style(), "Names & words" => Words(), "Snippets" => Snippets(), "On screen" => OnScreen(), "Sounds" => SoundsPage(),
        "Models" => Models(), "Privacy" => Privacy(), "Plugins" => Plugins(), "Stats" => Stats(), "About" => About(), _ => General() };
    private static UIElement Page(params UIElement?[] all) => V(26, all);
    /// A line being said and what it turns into, in a banner.
    private static UIElement Said(Example[] e, bool follows = true) => Banner(138, new SpokenShow(e, follows, 15.5, 23, false).At(26, 0, 26, 0));
    private static UIElement Hint(string s) => T(s, 12.5, Theme.Faint).At(4, 0, 4, 0);
    private static UIElement Bin(string name, Action act) => Small("\uE738", name, act);
    /// Boxes to add something, under a list.
    private static Border Adding(UIElement e) => Box(e, null, 0, new(15, 10, 15, 10));

    private static UIElement General() => Page(
        Live(() => Banner(178, new KeyStage(C.TalkKey)), () => C.TalkKey), KeysCard("Keys"), LookPicker(),
        Card("App", Switch("Open when my PC starts", LoginItem.IsOn, LoginItem.Set), MicrophonePick(),
            Row("Setup guide", "Go through your choices again.", Quiet("Replay", () => SetupWindow.Show())), Row("Uninstall iMutter", "Removes the app and its models. It asks first.", Quiet("Uninstall…", Uninstall.Ask))));

    private static UIElement Talking() => Page(
        Live(() => Said(C.FixesCorrections ? Scenes.Live : Scenes.Plain, !C.ThinkOutLoud), () => (C.ThinkOutLoud, C.FixesCorrections)),
        Live(() => Card("While you talk", Switch("Fix “wait, I meant…” as I go", C.FixesCorrections, on => Set(c => c.FixesCorrections = on)),
            Switch("Voice edits", C.VoiceEdits, on => Set(c => c.VoiceEdits = on), "“Scratch that”, “change Tuesday to Thursday”, or select text and say how to change it."),
            Pick("When to type", C.ThinkOutLoud ? "Types the finished text whenever you pause." : "Words land as you say them, then get fixed.", C.ThinkOutLoud, [(true, "Once it’s sure"), (false, "As I talk")], v => Main.Post(() => Set(c => c.ThinkOutLoud = v))),
            Switch("Literal mode", C.Literal, on => Set(c => c.Literal = on), "Always type exactly what I say.")), () => (C.ThinkOutLoud, C.Literal)),
        VoiceCard(), SendItCard());

    private static UIElement VoiceCard() {
        double? progress = null; string problem = ""; CancellationTokenSource? stop = null; Live card = null!;
        async void Teach() {
            problem = ""; progress = 0; stop = new(); var t = stop.Token; card.Redo(); var microphone = new Microphone();
            try {
                if (!await Downloads.Shared.GetVoice()) { if (!t.IsCancellationRequested) problem = "Couldn’t download the voice model. Check your internet."; return; }
                List<float> heard = []; try { await microphone.Start(C.Microphone); } catch { problem = "The microphone didn’t start."; return; }
                while (heard.Count < 16000 * 12 && !t.IsCancellationRequested) { await Task.Delay(100); var part = microphone.Take(); if (microphone.Level > 0.15) heard.AddRange(part); /* Quiet moments don't count. */ progress = Math.Min(heard.Count / 192_000.0, 1); card.Redo(); }
                microphone.Stop(); if (t.IsCancellationRequested) return;
                if (await Voice.Learn([.. heard])) Set(c => c.OnlyMyVoice = true); else problem = "That didn’t work. Try again somewhere quieter.";
            } catch (Exception e) { Main.Report(e); problem = "That didn’t work. Try again somewhere quieter."; } finally { microphone.Stop(); progress = null; card.Redo(); }
        }
        card = Live(() => {
            bool taught = Voice.IsTaught; var get = Downloads.Shared.VoiceModel; bool isGetting = get.Kind == Downloads.Kind.Downloading;
            return Card("Your voice", Switch("Only listen to me", C.OnlyMyVoice && taught, on => Set(c => c.OnlyMyVoice = on), taught ? "Ignores other people talking nearby." : "Teach iMutter your voice first.", taught),
                Row("Teach my voice", isGetting ? "Getting a small voice model first." : progress != null ? "Read anything out loud until the bar fills." : problem == "" ? "Takes 12 seconds and stays on this PC." : problem,
                    progress is { } p ? H(9, Bar(isGetting ? get.Progress : p, 110), Quiet("Cancel", () => stop?.Cancel())) : H(8, taught ? Quiet("Forget", () => { Voice.Forget(); Set(c => c.OnlyMyVoice = false); card.Redo(); }) : null, Quiet(taught ? "Redo" : "Start", Teach))));
        }, () => (Downloads.Shared.VoiceModel, Voice.IsTaught));
        card.Unloaded += (_, _) => stop?.Cancel(); return card;
    }

    // MARK: Assistant

    private static readonly (string, string)[] things = [
        ("Search", "“Search for whale facts”, “open Chrome and search for shoes”, “search YouTube for guitar lessons”"), ("Math", "“What’s 18% of 42?”, then “what was that plus 5?”, then “type the answer”"), ("Timers", "“Set a pasta timer for 8 minutes”, “how much time is left?”, “stop the timer”"),
        ("Reminders", "“Remind me to call Mom at 5”, “remind me tomorrow morning to pack”"), ("Music", "“Pause”, “next song”, “turn it up”, “set the volume to 30%”"), ("Clicking", "Anything you can see: “press liked videos”, “press the like button”, “start the timer”"),
        ("Tabs and apps", "“New tab”, “go to the tab about pizza”, “open Notepad”, “full screen”"), ("Videos", "“Transcribe the video I’m watching”, “stop transcribing”")];
    private static UIElement Assistant() => Live(() => {
        var list = V(11, [.. things.Select(t => { var g = new Grid { ColumnDefinitions = { new() { Width = new(118) }, new() { Width = new(1, GridUnitType.Star) } } }; g.Children.Add(T(t.Item1, 14, null, Medium)); var says = T(t.Item2, 14, Theme.Faint); Grid.SetColumn(says, 1); g.Children.Add(says); return (UIElement)g; })]);
        return Page(Banner(210, new AssistantStage(C.DoesOrders, true)), Card("", Switch("Assistant", C.DoesOrders, on => Main.Post(() => Set(c => c.DoesOrders = on)), C.DoesOrders ? "Does things when that’s all you say. If you didn’t mean it, say “no no, type it”." : "Off. iMutter only types.")),
            C.DoesOrders ? Commands() : null, C.DoesOrders ? V(14, B("Things to say", 16, Semi).Findable("Things to say"), list) : null);
    }, () => C.DoesOrders);

    private static UIElement Commands() {
        Guid? open = null; var all = new Stack { Gap = 9 };
        void Add() { bool isFirst = C.Commands.Count == 0; var n = new Command { Say = isFirst ? "Homework time" : "", Steps = isFirst ? [new() { Kind = Command.Kind.Site, What = "docs.google.com" }, new() { Kind = Command.Kind.Order, What = "pause the music" }] : [new() { Kind = Command.Kind.App }] }; open = n.Id; Set(c => c.Commands.Add(n)); Fill(); }
        void Fill() {
            all.Children.Clear(); all.Children.Add(Ends(B("Your commands", 16, Semi).At(2).Findable("Your commands"), C.Commands.Count > 0 ? Quiet("New command", Add) : null));
            if (C.Commands.Count == 0) { var b = Big("Make one", Add); b.HorizontalAlignment = Kit.Left; all.Children.Add(Box(V(5, T("Say one thing, get a bunch done", 15, null, Medium), T("Like “homework time” opening your docs and pausing the music.", 13, Theme.Faint), b.At(0, 9)), Theme.Card, 15, new(20))); }
            foreach (var c in C.Commands.ToList()) all.Children.Add(One(c));
        }
        UIElement One(Command c) {
            bool isOpen = open == c.Id; var title = T(c.Say == "" ? "New command" : $"“{c.Say}”", 14.5, null, Medium); var body = V(0);
            static string Name(Command.Step s) { var w = s.Kind is Command.Kind.App or Command.Kind.File ? Path.GetFileNameWithoutExtension(s.What) is { Length: > 0 } n && s.Kind == Command.Kind.App ? AppName(n.Low()) : Path.GetFileName(s.What) : s.What; return w == "" ? Command.NameOf(s.Kind) : w; }
            var arrow = I("\uE70D", 11, Theme.Faint); if (isOpen) { arrow.RenderTransform = new RotateTransform(180); arrow.RenderTransformOrigin = new(0.5, 0.5); }
            var head = Box(Ends(V(1, title, isOpen ? null : T(c.Steps.Select(Name).Joined(", "), 12.5, Theme.Faint, wraps: false)), arrow), Brushes.Transparent, 0, new(16, 7, 16, 8)); head.MinHeight = 52; body.Children.Add(new Tap(head, () => { open = isOpen ? null : c.Id; Fill(); }, c.Say == "" ? "New command" : c.Say));
            if (isOpen) {
                var warning = T("", 12.5, Theme.Warn); void Warn(string problem = "") { var said = Phrase.Bare(c.Say); warning.Text = said != "" && C.Commands.Any(o => o.Id != c.Id && Phrase.Bare(o.Say) == said) ? "Another command already uses these words." : said != "" && said.Length < 4 ? "Something longer is easier to hear right." : problem; warning.Visibility = warning.Text == "" ? Visibility.Collapsed : Visibility.Visible; }
                var tries = new Grid(); void Ready() { tries.Children.Clear(); tries.Children.Add(Quiet("Try it", async () => { Warn(); if (await TypingField.Make() is { } f && await Actions.Run([new Order.Custom(c)], f) is var (r, _) && r is Result.Failed no) Warn(no.Why); }, isOn: c.IsReady)); }
                void Changed() { Set(_ => { }); Ready(); Warn(); }
                UIElement Line(string label, UIElement e) { var l = T(label, 14, Theme.Faint).Sized(82); return Starts(l, e, 6); }
                var steps = V(10); void Steps() {
                    steps.Children.Clear(); foreach (var s in c.Steps.ToList()) {
                        var off = T("", 12.5, Theme.Warn); void Check() { var w = s.What.Trim(); bool isOff = w != "" && s.Kind switch { Command.Kind.Site => Command.Address(w) == null, Command.Kind.Order => Orders.Read(w, new() { Apps = Apps.All, IsBrowser = true, HasMusic = true, HasTimer = true, JustDid = true }) == null, _ => w.Contains('\\') && !File.Exists(w) && !Directory.Exists(w) }; off.Text = !isOff ? "" : s.Kind switch { Command.Kind.Site => "That isn’t a web address.", Command.Kind.Order => "iMutter doesn’t know that one.", Command.Kind.App => "That app isn’t there any more.", _ => "That file isn’t there any more." }; off.Visibility = isOff ? Visibility.Visible : Visibility.Collapsed; }
                        UIElement what = s.Kind switch {
                            Command.Kind.Site => Field("A website, like docs.google.com", s.What, t => { s.What = t; Changed(); Check(); }), Command.Kind.Order => Field("Anything iMutter knows, like “full screen”", s.What, t => { s.What = t; Changed(); Check(); }),
                            Command.Kind.App => Ends(T(s.What == "" ? "Open an app" : Name(s)), Quiet(s.What == "" ? "Choose…" : "Change…", () => ChooseApp(a => { s.What = a.Path; Changed(); Steps(); }))), _ => Ends(T(s.What == "" ? "Open a file" : Name(s), wraps: false), Quiet(s.What == "" ? "Choose…" : "Change…", () => { var d = new Microsoft.Win32.OpenFileDialog { Title = "Choose a file" }; if (d.ShowDialog() == true) { s.What = d.FileName; Changed(); Steps(); } })) };
                        Check(); steps.Children.Add(Line(s == c.Steps[0] ? "Do this" : "then", Ends(V(4, what, off), Bin("Remove step", () => { c.Steps.Remove(s); Changed(); Steps(); }), 6)));
                    }
                }
                Steps(); Ready(); Warn();
                Tap add = null!; add = Quiet("Add a step", () => { var m = new ContextMenu { HasDropShadow = false }; foreach (var k in Enum.GetValues<Command.Kind>()) { var i = new MenuItem { Header = Command.NameOf(k), Icon = I(k switch { Command.Kind.App => "\uE737", Command.Kind.Site => "\uE774", Command.Kind.Order => "\uE720", _ => "\uE8A5" }, 13) }; i.Click += (_, _) => { c.Steps.Add(new() { Kind = k }); Changed(); Steps(); }; m.Items.Add(i); } m.PlacementTarget = add; m.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom; m.IsOpen = true; }, icon: "\uE710");
                body.Children.Add(Box(V(10, Line("When I say", Field("Homework time", c.Say, t => { c.Say = t; title.Text = t == "" ? "New command" : $"“{t}”"; Changed(); })), steps, warning, Ends(H(8, add, tries).Put(Kit.Left), Quiet("Delete", () => { Set(n => n.Commands.RemoveAll(o => o.Id == c.Id)); Fill(); })).At(0, 4)), null, 0, new(16, 0, 16, 16)));
            }
            return Box(body, Theme.Card, 15);
        }
        Fill(); return all;
    }

    // MARK: Transcribe

    private static UIElement Transcribe() {
        var t = Transcriber.Shared; bool isOver = false; Live page = null!;
        page = Live(() => t.State != Transcriber.Stage.Done && t.Words == "" ? Start() : Result(), () => (t.State, t.State != Transcriber.Stage.Done && t.Words == "", t.Name, t.Why));
        UIElement Start() {
            bool isBusy = t.State == Transcriber.Stage.Working, asks = t.State == Transcriber.Stage.NeedsHelper; FrameworkElement inside;
            if (isBusy) inside = V(10, Live(() => B(t.Doing + "…", 19, Semi, align: TextAlignment.Center), () => t.Doing), T(t.Name, 14, Theme.Faint, wraps: false, align: TextAlignment.Center), Live(() => Bar(t.Progress, 240).Put(Center), () => Math.Floor(t.Progress * 200)).At(0, 6), Centered(Quiet("Stop", t.Stop, false, "\uE71A")).At(0, 8));
            else if (asks) inside = V(10, B("One more thing for video sites", 19, Semi, align: TextAlignment.Center), Narrow(T("YouTube, Vimeo and most other sites need yt-dlp, a free program from GitHub. iMutter gets it once and keeps it to itself. Only use it on videos you’re allowed to.", 14, Theme.Faint, align: TextAlignment.Center), 390), Centered(Big("Get yt-dlp", t.GetHelper, true)).At(0, 8));
            else inside = V(10, t.State == Transcriber.Stage.Failed ? Narrow(T(t.Why, 15, Theme.Warn, Medium, align: TextAlignment.Center), 400).At(0, 0, 0, 4) : null, B(isOver ? "Let go!" : "Drop a sound or video here", 19, Semi, align: TextAlignment.Center), Centered(Quiet("Choose a file", t.Choose, false)));
            var ring = new System.Windows.Shapes.Rectangle { RadiusX = 18, RadiusY = 18, StrokeThickness = 1.5, Stroke = isOver ? Theme.Accent : Theme.Fade(Theme.Edge, 0.55), StrokeDashArray = isBusy || asks ? null : [4, 3.4] };
            var drop = Z(Box(null, isOver ? Theme.MarkFill : Theme.Card, 18), ring, inside.Put(HorizontalAlignment.Stretch, Mid).At(24, 24, 24, 24)).Sized(tall: 270); drop.Background = Brushes.Transparent;
            if (isBusy || asks) return drop;
            var go = new Grid(); void Go() { go.Children.Clear(); go.Children.Add(Big("Go", () => t.Show(t.Link), isOn: t.Link.Trim() != "")); } Go();
            return V(14, drop, Ends(Field("Or paste a link: YouTube, Vimeo, an MP3, anything", t.Link, s => { t.Link = s; Go(); }, () => { if (t.Link.Trim() != "") t.Show(t.Link); }), go, 10),
                T("Watching something? Say “transcribe the video I’m watching”, or drag a file or link to where the black shape comes out.", 12.5, Theme.Faint, align: TextAlignment.Center), T("Files stay on this PC. For a link, iMutter only goes online to get the video.", 12.5, Theme.Faint, align: TextAlignment.Center));
        }
        UIElement Result() {
            var name = B(t.Name, 18, Semi); name.TextWrapping = TextWrapping.NoWrap; name.TextTrimming = TextTrimming.CharacterEllipsis;
            var box = new TextBox { Text = t.Words, FontSize = 15, Height = 380, TextWrapping = TextWrapping.Wrap, AcceptsReturn = true, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalContentAlignment = Top, IsReadOnly = t.IsWorking, IsUndoEnabled = !t.IsWorking }.Named("What was said"); string shown = t.Words; box.TextChanged += (_, _) => { if (!t.IsWorking) t.Words = box.Text; };
            Action more = () => Main.Post(() => { if (!t.IsWorking || shown.Length == t.Words.Length) return; bool isLow = box.VerticalOffset + box.ViewportHeight > box.ExtentHeight - 30;
                // Only what's new, since hours of talking are a lot to put in again every time.
                if (t.Words.StartsWith(shown, StringComparison.Ordinal)) box.AppendText(t.Words[shown.Length..]); else box.Text = t.Words; shown = t.Words; if (isLow) box.ScrollToEnd(); }); box.Loaded += (_, _) => t.Changed += more; box.Unloaded += (_, _) => t.Changed -= more;
            Tap copy = null!; var slot = new Grid(); async void Copy() { Clip.Write(t.Words); slot.Children.Clear(); slot.Children.Add(Big("Copied!", Copy)); await Task.Delay(1500); slot.Children.Clear(); slot.Children.Add(copy); } copy = Big("Copy", Copy); slot.Children.Add(copy);
            var note = t.State == Transcriber.Stage.Failed ? T(t.Why, 13, Theme.Warn) : t.IsWorking ? (UIElement)Live(() => H(10, Bar(t.Progress, 150), T($"{Math.Floor(t.Progress * 100)}%", 13, Theme.Faint)), () => Math.Floor(t.Progress * 200)) : T(t.Note, 13, Theme.Faint);
            return V(16, Ends(name, t.IsWorking ? null : Quiet("New one", t.Clear)), V(14, box, Ends(note, H(10, t.IsWorking ? Quiet("Stop", t.Stop, false, "\uE71A") : null, Quiet("Save…", Save, false), slot))));
        }
        void Save() {
            var name = Path.GetExtension(t.Name) is { Length: > 1 and < 6 } ? Path.GetFileNameWithoutExtension(t.Name) : t.Name; foreach (var c in Path.GetInvalidFileNameChars()) name = name.Replace(c, '-');
            var d = new Microsoft.Win32.SaveFileDialog { FileName = name + ".txt", Filter = "Text|*.txt" }; if (d.ShowDialog() == true) try { File.WriteAllText(d.FileName, t.Words); } catch (Exception e) { MessageBox.Show(e.Message, "iMutter"); }
        }
        var all = Box(page, Brushes.Transparent).Findable("Transcribe a file or link"); Drops.Attach(all, true);
        void Over(bool on) { if (isOver == on) return; isOver = on; if (!t.IsWorking && t.Words == "") page.Redo(); } all.DragOver += (_, d) => Over(d.Effects != DragDropEffects.None); all.DragLeave += (_, _) => Over(false); all.Drop += (_, _) => Over(false);
        return all;
    }
    private static FrameworkElement Centered(FrameworkElement e) => e.Put(Center); private static FrameworkElement Narrow(FrameworkElement e, double most) { e.MaxWidth = most; return e; }

    // MARK: How it writes

    private static UIElement Cleanup() => Page(Live(() => Said(Scenes.Ums(C.Fillers)), () => C.Fillers),
        Card("Fix", Pick("Filler words", "um, uh, like, you know", C.Fillers, [.. Enum.GetValues<Fillers>().Select(f => (f, f.Name()))], v => Set(c => c.Fillers = v)), Switch("Make paragraphs", C.MakesParagraphs, on => Set(c => c.MakesParagraphs = on), "Breaks up long dictations where the subject changes. Chats stay in one piece.")),
        Card("Context", Switch("Understand what’s on screen", C.UsesNearbyText, on => Set(c => c.UsesNearbyText = on), "Uses the app, website and names around you to get words right. It stays on this PC, and nothing is saved.")));

    private static UIElement Style() {
        string shown = "Texting"; WritingStyle S() => C.Styles.First(s => s.Name == shown); var parts = new Stack { Gap = 26 };
        var stage = Live(() => Banner(210, Narrow((FrameworkElement)StyleStage.Make(S()), 440)), () => (shown, S().Apply(StyleStage.Sample, [], true)));
        void Fill() { parts.Children.Clear(); parts.Children.Add(Live(() => Card("Tone", Pick("How should it sound?", S().Feel.About(), S().Feel, [.. Enum.GetValues<Tone>().Select(t => (t, t.Name()))], v => Main.Post(() => Set(_ => S().Tone = v)))), () => S().Feel)); parts.Children.Add(V(10, B("Short forms", 16, Semi).Findable("Short forms"), Shorthand(S))); }
        Fill();
        var where = Live(() => {
            var names = C.Styles.Select(s => (s.Name, s.Name == "Everything else" ? "Other" : s.Name)).ToArray();
            List<UIElement?> rows = [.. C.StyleForApp.Keys.GroupBy(AppName).OrderBy(g => g.Key, StringComparer.OrdinalIgnoreCase).Select(g => (UIElement)Row(g.Key, "", H(6, Segments(g.Key, C.StyleForApp[g.First()], names, v => Set(c => { foreach (var id in g) c.StyleForApp[id] = v; }), false), Bin("Remove " + g.Key, () => Set(c => { foreach (var id in g) c.StyleForApp.Remove(id); })))))];
            rows.Add(Pick("Everything else", "", C.OtherStyle, [.. C.Styles.Select(s => (s.Name, s.Name))], v => Set(c => c.OtherStyle = v))); rows.Add(Row("Add an app", "", Quiet("Choose…", () => ChooseApp(a => Set(c => c.StyleForApp.TryAdd(a.Exe, c.OtherStyle)))))); return Card("Which style where", [.. rows]);
        }, () => C.StyleForApp.Keys.Joined("|"));
        return Page(stage, V(10, B("Retype this the way you would", 16, Semi), StyleQuiz(() => shown, s => { shown = s; Fill(); stage.Redo(); })).Findable("Writing style"), parts, Card("", Switch("Learn from my corrections", C.LearnsStyle, on => Set(c => c.LearnsStyle = on), "Fix something iMutter typed, like “because” to “bc” or a capital letter, and it does it your way from then on.")), where);
    }

    private static UIElement Words() {
        Guid? listening = null; Live words = null!, phrases = null!; string fresh = "", heard = "", meant = "";
        async void Say(KnownWord w) {
            listening = w.Id; words.Redo(); var microphone = new Microphone();
            try {
                await microphone.Start(C.Microphone); await Task.Delay(2400); var sound = microphone.Take(); microphone.Stop();
                var clean = (await SpeechEngine.Shared.Transcribe(sound)).Trim().Trim('.', ',', '!', '?', ' ');
                // A common word on its own would be replaced everywhere, so only keep unusual ones.
                if (clean != "" && clean.Low() != w.Word.Low() && (clean.Contains(' ') || Rules.IsProper(clean)) && !w.HeardAs.Contains(clean)) Set(_ => w.HeardAs.Add(clean));
            } catch (Exception e) { Main.Report(e); } finally { microphone.Stop(); listening = null; words.Redo(); }
        }
        words = Live(() => {
            TextBox box = null!; void Add() { var w = fresh.Trim(); if (w == "" || C.Words.Any(o => o.Word == w)) return; fresh = ""; Set(c => c.Words.Add(new() { Word = w })); }
            List<UIElement?> rows = [.. C.Words.Select(w => (UIElement)Row(w.Word, listening == w.Id ? "Listening. Say it once…" : w.HeardAs.Count == 0 ? "Say it so iMutter knows how it sounds to the speech model." : "Also heard as " + w.HeardAs.Select(h => $"“{h}”").Joined(", "), H(6, Quiet("Say it", () => Say(w), isOn: listening == null), Bin("Remove " + w.Word, () => Set(c => c.Words.RemoveAll(o => o.Id == w.Id))))))];
            box = Field("Add a name or word", fresh, t => fresh = t, Add); rows.Add(Adding(Ends(box, Quiet("Add", Add), 8))); return Card("Always spell these right", [.. rows]);
        }, () => C.Words.Select(w => w.Word + w.HeardAs.Count).Joined("|"));
        phrases = Live(() => {
            void Add() { var one = new KnownPhrase { Heard = heard.Trim(), Meant = meant.Trim() }; if (one.Heard == "" || one.Meant == "" || one.Heard == one.Meant) return; heard = meant = ""; Set(c => c.Phrases = iMutter.Phrases.Add(one, c.Phrases)); }
            List<UIElement?> rows = [.. C.Phrases.Select(p => (UIElement)Row($"“{p.Heard}”", $"Becomes “{p.Meant}”", Bin("Remove " + p.Heard, () => Set(c => c.Phrases.RemoveAll(o => o.Id == p.Id)))))]; var two = new Tiles { Columns = 2 }; two.Children.Add(Field("When it hears", heard, t => heard = t)); two.Children.Add(Field("Type this", meant, t => meant = t, Add));
            rows.Add(Box(V(8, Ends(two, Quiet("Add", Add), 8), C.Phrases.Count == 0 ? T("Or choose “That was wrong” in iMutter’s menu, fix the words, and iMutter adds them here.", 12.5, Theme.Faint) : null), null, 0, new(15, 10, 15, 12))); return Card("Phrases to remember", [.. rows]);
        }, () => C.Phrases.Select(p => p.Heard + p.Meant).Joined("|"));
        return Page(Said([new("ask zeez if I mutter is open", "Ask Aziz if iMutter is open.", "Aziz")]), words, phrases, Card("Learning", Switch("Learn from my fixes", C.LearnsFromFixes, on => Set(c => c.LearnsFromFixes = on), "If you correct a name by hand, iMutter remembers it.")));
    }

    private static UIElement Snippets() {
        // The person's own snippets, or one to show the idea.
        Example[] Shown() { var mine = C.Snippets.Where(s => s.Say != "" && s.Get != "").Take(4).Select(s => new Example(s.Say, s.Get)).ToArray(); return mine.Length == 0 ? [new("running late", "Running late, be there in [minutes]!")] : mine; }
        var list = Live(() => Card("Say this, get that", [.. C.Snippets.Select(s => { var a = Field("When I say", s.Say, t => Set(_ => s.Say = t), wide: 160); return (UIElement)Box(Starts(a, Ends(Starts(I("\uE72A", 12, Theme.Faint), Field("Type this", s.Get, t => Set(_ => s.Get = t), null, true), 8), Bin("Remove snippet", () => Set(c => c.Snippets.RemoveAll(o => o.Id == s.Id))), 6), 8), null, 0, new(15, 8, 15, 8)); }), Row("New snippet", "", Quiet("Add", () => Set(c => c.Snippets.Add(new()))))]), () => C.Snippets.Select(s => s.Id.ToString()).Joined("|"));
        return Page(Live(() => Said(Shown(), false), () => C.Snippets.Count), list, Hint("Put blanks in [brackets]. The first one is selected after typing, so you can fill it in."));
    }

    // MARK: Look and sound

    private static UIElement OnScreen() {
        int shown = 1; var edge = new EdgeCard { IsOn = true, Level = () => Overlay.Talk(Overlay.Now) };
        void Fill() { (edge.Side, edge.IsError, edge.Size, edge.Top) = (C.Side, shown == 2, C.BubbleSize, C.Side == Side.Top ? 0 : 24); edge.Words = shown == 1 ? "See you Thursday. Bring the blue folder!" : shown == 2 ? "The microphone didn’t start." : ""; edge.Wake(); }
        Fill(); Action again = Fill; edge.Loaded += (_, _) => Settings.Shared.Changed += again; edge.Unloaded += (_, _) => Settings.Shared.Changed -= again;
        var pick = Segments("Preview", shown, [(0, "Listening"), (1, "Your words"), (2, "Error")], v => { shown = v; Fill(); }, false).Put(Center, Bottom).At(0, 0, 0, 16);
        return Page(Banner(264, Z(edge, pick)), Card("Look", Switch("Show it while I talk", C.ShowsBubble, on => Set(c => c.ShowsBubble = on), "Problems and questions always show."), SidePick(), SizeRow(), Switch("Changed words shimmer", C.Shimmer, on => Set(c => c.Shimmer = on), "In apps that say where their text is.")));
    }

    private static UIElement SoundsPage() => Page(Banner(190, SoundStage.Make(70)), Box(SoundPicker()).Findable("Sounds"), MusicCard());

    /// Little windows to pick white, dark or automatic from.
    private static UIElement LookPicker() => Live(() => {
        static UIElement Page(bool dark) {
            Brush text = new SolidColorBrush(dark ? Color.FromArgb(66, 255, 255, 255) : Color.FromArgb(33, 0, 0, 0)), page = new SolidColorBrush(dark ? Theme.Hex(0x2B2B2B) : Colors.White); static Border Line(Brush b, double w, double h, double r) => Box(null, b, r).Sized(w, h).Put(double.IsNaN(w) ? HorizontalAlignment.Stretch : Kit.Left);
            var side = new Grid { Width = 46, Background = Brushes.Black, ClipToBounds = true }; side.Children.Add(new System.Windows.Shapes.Path { Data = EdgeShape.Make(Side.Right, 40, 12, 14, new(46, 88)), Fill = page });
            side.Children.Add(V(8, [.. Enumerable.Range(0, 5).Select(i => (UIElement)Line(new SolidColorBrush(i == 0 ? dark ? Colors.White : Colors.Black : Color.FromArgb(115, 255, 255, 255)), 24, 4, 2))]).At(13, 18));
            var g = Starts(side, Box(V(7, Line(text, double.NaN, 28, 5), Line(text, double.NaN, 5, 2.5), Line(text, 52, 5, 2.5)), page, 0, new(9)), 0).Sized(tall: 88); foreach (FrameworkElement e in g.Children) e.VerticalAlignment = VerticalAlignment.Stretch; return g;
        }
        var t = new Tiles { Columns = 3, Gap = 12 };
        foreach (var l in Enum.GetValues<Look>()) {
            bool on = C.Look == l; var inside = Z(l == Look.Dark ? null : Page(false), l == Look.Dark ? Page(true) : null); if (l == Look.System) { var half = Page(true); inside.Children.Add(half); inside.SizeChanged += (_, _) => half.Clip = new RectangleGeometry(new(inside.ActualWidth / 2, 0, inside.ActualWidth, 88)); }
            Round(inside, 9); t.Children.Add(new Tap(V(8, Box(inside, null, 11, new(on ? 0 : 1.5), on ? Theme.Ink : Theme.Line, on ? 2.5 : 1), T(l.Name(), 13, on ? Theme.Ink : Theme.Faint, on ? Semi : Medium, align: TextAlignment.Center)), () => Set(c => c.Look = l), "Appearance: " + l.Name()));
        }
        return V(9, B("Appearance", 16, Semi).At(2).Findable("Appearance"), t);
    }, () => C.Look);

    // MARK: Everything else

    private static UIElement Models() => Page(MemoryStage(),
        Live(() => Card("On this PC", Row("Listening", "Parakeet by NVIDIA, about 660 MB.", Status(d => d.Speech, Downloads.Shared.GetSpeech, Downloads.Shared.CancelSpeech, () => Remove("Remove Parakeet?", "iMutter can’t hear you without it. You can download it again whenever you want.", Downloads.Shared.RemoveSpeech))), Row("Understanding", "Gemma 4 by Google, 5.2 GB.", Status(d => d.Language, Downloads.Shared.GetLanguage, Downloads.Shared.CancelLanguage, () => Remove("Remove Gemma?", "iMutter still types, but it can’t clean up what you say as well. You can download it again whenever you want.", Downloads.Shared.RemoveLanguage))),
            Live(() => Row("Video links", Links.OwnsHelper ? "yt-dlp, a free program that gets the sound from YouTube, Vimeo and other sites." : "Not here yet. iMutter asks the first time you need it.", Links.OwnsHelper ? Quiet("Remove", () => { Links.RemoveHelper(); Set(_ => { }); }) : null), () => Links.OwnsHelper),
            Downloads.Space is > 1_000_000 and var space ? Row("Remove all models", $"Frees {Fetch.Size(space)}. Your settings and words stay.", Quiet("Remove…", () => Remove("Remove all models?", "iMutter can’t hear you without them. You can download them again whenever you want.", Downloads.Shared.RemoveAll))) : null), () => (Downloads.Shared.Speech.Kind, Downloads.Shared.Language.Kind, Downloads.Shared.VoiceModel.Kind)),
        Card("Memory", Pick("Unload when idle", "Frees about 5 GB. The next use takes a moment longer.", C.UnloadMinutes, UnloadTimes, v => Set(c => c.UnloadMinutes = v)), Switch("Unload on low battery", C.UnloadsOnLowBattery, on => Set(c => c.UnloadsOnLowBattery = on))));

    private static async void Remove(string title, string about, Func<Task> remove) { if (MessageBox.Show(about, title, MessageBoxButton.OKCancel, MessageBoxImage.None, MessageBoxResult.Cancel) == MessageBoxResult.OK) try { await remove(); } catch (Exception e) { Main.Report(e); } }

    /// How much memory iMutter is using, next to what this PC has.
    private static UIElement MemoryStage() {
        var number = B("", 48, Heavy, Theme.Deep); var what = T("", 14, Theme.Deep, Medium); var fill = Box(null, Theme.Accent, 5).Sized(10, 10).Put(Kit.Left); var track = Z(Box(null, Theme.Fade(Theme.Deep, 0.12), 5), fill).Sized(tall: 10); var slot = new Grid { VerticalAlignment = Bottom }; bool isBusy = false; double whole = Memory.Whole;
        async void Change() { isBusy = true; Button(); try { if (LanguageModel.Shared.IsLoaded) LanguageModel.Shared.Unload(); else await LanguageModel.Shared.Load(); } catch (Exception e) { Main.Report(e); what.Text = e is Trouble ? e.Message : "It didn’t start. Restart iMutter and try again."; } isBusy = false; Look(); }
        void Button() { slot.Children.Clear(); var b = Big(isBusy ? "One moment…" : LanguageModel.Shared.IsLoaded ? "Free it now" : "Load now", Change, isOn: !isBusy && Downloads.Shared.Language.Kind == Downloads.Kind.Ready); slot.Children.Add(b); }
        async void Look() { long used = await Task.Run(Memory.Used); double now = used / 1e9; number.Text = $"{now:0.0} GB"; if (!isBusy) what.Text = LanguageModel.Shared.IsLoaded ? "of memory in use. Ready to go." : "of memory in use. Gemma loads when you talk."; fill.To(FrameworkElement.WidthProperty, Math.Max(10, track.ActualWidth * Math.Min(now / Math.Max(1, whole), 1)), 0.6); if (!isBusy) Button(); }
        var all = V(13, Ends(V(0, number, what), slot), track, T($"This PC has {Math.Round(whole)} GB", 12.5, Theme.Deep, Medium, align: TextAlignment.Right)).Put(HorizontalAlignment.Stretch, Mid).At(26, 0, 26, 0);
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) }; timer.Tick += (_, _) => Look(); all.Loaded += (_, _) => { Look(); timer.Start(); }; all.Unloaded += (_, _) => timer.Stop(); Button();
        return Banner(172, all);
    }

    private static UIElement Privacy() => Page(Banner(178, new QuoteShow(Scenes.Privacy, 38)),
        Starts(I("\uE72E", 14, Theme.Faint), T("What you say stays on this PC. The internet is only used to download models, check for updates, get a link you want transcribed, and open searches and websites you ask for.", 13, Theme.Faint), 9).At(4, 0, 4, 0),
        Card("Your words", Pick("Keep history", "", C.History, Keeps, v => { Set(c => c.History = v); History.Shared.Tidy(); }), Row("Clear history", "Removes recent dictations now.", Quiet("Clear", History.Shared.Clear)), Switch("Turn off in password fields", C.SkipsPasswords, on => Set(c => c.SkipsPasswords = on))),
        Card("Mistakes", Row("Mistake file", "“That was wrong” in the menu saves the mistake here. Nothing is sent automatically. You can email it to jonah@jonahfeinberg.com if you want; read it first and take out anything private.", Quiet("Open", () => { if (!File.Exists(Paths.Mistakes)) Paths.Write(Paths.Mistakes, ""); Shell.Open(Paths.Mistakes); }))),
        Card("Permissions", Ticking(() => AudioDevices.IsAllowed, ok => Row("Microphone access", "To hear you.", ok ? T("Allowed", 14, Theme.Faint) : Quiet("Allow", () => Shell.Open("ms-settings:privacy-microphone"))))));
    /// Looks again every second, for things Windows doesn't tell about.
    public static UIElement Ticking<TOne>(Func<TOne> now, Func<TOne, UIElement> make) { var g = new Grid(); var last = now(); g.Children.Add(make(last)); var t = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) }; t.Tick += (_, _) => { var n = now(); if (Equals(n, last)) return; last = n; g.Children.Clear(); g.Children.Add(make(n)); }; g.Loaded += (_, _) => t.Start(); g.Unloaded += (_, _) => t.Stop(); return g; }

    private static UIElement Plugins() {
        Live page = null!; page = Live(() => {
            var all = Plugin.All(); var empty = all.Count > 0 ? null : V(7, I("\uEA86", 30).At(0, 0, 0, 4), T("No plugins yet", 16, null, Semi, align: TextAlignment.Center), T("Drop a plugin into the folder and it shows up here.", 13, Theme.Faint, align: TextAlignment.Center)).At(0, 34, 0, 34);
            return Page(empty, Card(all.Count == 0 ? "" : "Installed", [.. all.Select(p => (UIElement)Switch(p.About.Name, C.PluginsOn.Contains(p.Id), on => Set(c => { c.PluginsOn.Remove(p.Id); if (on) c.PluginsOn.Add(p.Id); }), p.About.About ?? "")),
                Row("Plugins folder", "Each plugin is a folder with a script that changes your finished text. Only turn on ones you trust: they can do anything a program can.", H(8, Quiet("Reload", () => page.Redo()), Quiet("Open folder", () => Shell.Open(Paths.Plugins))))]));
        }, () => 0); return page;
    }

    private static UIElement Stats() => Live(() => {
        var t = History.Shared.All; double saved = Math.Max(0, t.Words / 40.0 * 60 - t.Seconds); var most = t.WordCounts.OrderByDescending(p => p.Value).ThenBy(p => p.Key, StringComparer.Ordinal).Take(5).ToList();
        static UIElement Tile(string title, string value) => Box(V(2, B(value, 27, Semi), T(title, 12.5, Theme.Faint)), Theme.Card, 15, new(15, 11, 15, 13)); static string Top(Dictionary<string, int> d) => d.Count == 0 ? "–" : d.MaxBy(p => p.Value).Key;
        var tiles = new Tiles { Columns = 3, Gap = 10 }; int minutes = (int)(saved / 60); foreach (var (a, b) in new[] { ("Time saved", minutes >= 60 ? $"{minutes / 60}h {minutes % 60}m" : $"{minutes}m"), ("Words a minute", t.Seconds > 5 ? $"{(int)(t.Words / t.Seconds * 60)}" : "–"), ("Minds changed", $"{t.Corrections:n0}"), ("Top emoji", Top(t.Emoji)), ("Top letter", Top(t.Letters).ToUpperInvariant()), ("Times you talked", $"{t.Dictations:n0}") }) tiles.Children.Add(Tile(a, b));
        UIElement? list = null; if (most.Count > 0) { double names = most.Max(m => { var x = T(m.Key); x.Measure(new(200, 40)); return x.DesiredSize.Width; }); list = V(12, B("Words you say most", 16, Semi), V(9, [.. most.Select(m => { var track = new Grid { Height = 8 }; var bar = Box(null, Theme.Accent, 4).Put(Kit.Left); track.Children.Add(bar); track.SizeChanged += (_, _) => bar.Width = Math.Max(8, track.ActualWidth * m.Value / most[0].Value); return (UIElement)Starts(T(m.Key, wraps: false).Sized(names + 2), Ends(track, T($"{m.Value:n0}", 14, Theme.Faint), 14), 14); })])); }
        return Page(Banner(178, V(3, B($"{t.Words:n0}", 70, Heavy, Theme.Deep, TextAlignment.Center), T(t.Words == 0 ? $"words so far. Hold {C.TalkKey.Words} and say something." : t.Words == 1 ? "word spoken instead of typed" : "words spoken instead of typed", 15, Theme.Deep, Medium, align: TextAlignment.Center)).Put(HorizontalAlignment.Stretch, Mid)).Findable("Stats"), tiles, list,
            Ends(Hint("Time saved is compared with typing 40 words a minute."), Quiet("Reset stats", History.Shared.ClearStats, isOn: t.Words > 0)));
    }, () => (History.Shared.All.Words, History.Shared.All.Dictations));

    private static UIElement About() {
        var u = Updates.Shared; var icon = new Image { Source = Art.Icon, Width = 88, Height = 88 }; RenderOptions.SetBitmapScalingMode(icon, BitmapScalingMode.HighQuality);
        return Page(Banner(250, V(0, icon, B("iMutter", 34, Heavy, Theme.Deep, TextAlignment.Center).At(0, 10), T("You mutter, it gets typed!", 15, Theme.Deep, Medium, align: TextAlignment.Center).At(0, 1), T("Version " + Updates.Version, 12.5, Theme.Fade(Theme.Deep, 0.8), align: TextAlignment.Center).At(0, 8)).Put(HorizontalAlignment.Stretch, Mid)),
            Card("", Live(() => Row("Updates", u.Message == "" ? "From GitHub." : u.Message, H(8, u.Found != null ? Quiet(u.Failed ? "Open GitHub" : "Update", () => { if (u.Failed) u.OpenPage(); else u.Install(); }, isOn: !u.IsBusy) : null, u.Found == null || u.Failed ? Quiet(u.Failed ? "Try again" : "Check for updates", () => { if (u.Failed) u.Install(); else u.Check(); }, isOn: !u.IsBusy) : null)), () => (u.Message, u.IsBusy, u.Failed, u.Found?.Version)),
                Switch("Check by itself", C.ChecksDaily, on => Set(c => c.ChecksDaily = on), "When iMutter opens, and every day at 12. It tells you if there’s a new version."), Row("Made by", "", Link("Jonah Feinberg", "https://jonahfeinberg.com")), Row("Contact", "", Link("jonah@jonahfeinberg.com", "mailto:jonah@jonahfeinberg.com", Theme.Ink)), Row("License", "Free and open source.", T("MIT"))));
    }
}
