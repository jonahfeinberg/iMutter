using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using static iMutter.Kit;
namespace iMutter;

/// Groups of settings that both the setup guide and the settings pages use.
static class Parts {
    public static Choices C => Settings.Shared.Choices;
    public static void Set(Action<Choices> change) => Settings.Shared.Change(change);
    public static Live Live(Func<UIElement?> make, Func<object?> key) => new(make, key);

    /// Shows a shortcut. Click it, then press new keys to change it.
    public static UIElement KeyPicker(string title, Func<Shortcut> now, Action<Shortcut> set, Func<Shortcut?> taken) {
        var g = new Grid(); bool listens = false; var problem = T("", 12, Theme.Warn, align: TextAlignment.Right); problem.MaxWidth = 210; var all = V(5, g, problem);
        void Fill() {
            g.Children.Clear(); UIElement inside;
            if (listens) { var words = T("Press new keys…", 14, null, Medium).At(0, 3, 0, 4); inside = words; if (!Theme.IsCalm) words.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(1, 0.5, TimeSpan.FromSeconds(0.6)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever }); } else inside = H(8, KeyCaps(now().Labels), I("\uE70F", 12, Theme.Faint));
            var box = Box(inside, listens ? Theme.MarkFill : Brushes.Transparent, 11, new(9, 4, 9, 4), listens ? Theme.Accent : Brushes.Transparent, 1.5); var t = new Tap(box, () => { if (listens) Stop(); else Listen(); }, $"{title} keys: {now().Words}. Change") { HorizontalAlignment = Kit.Right, Margin = new(0, 0, -9, 0) }; if (!listens) t.Hover = h => box.Background = h ? Theme.MarkFill : Brushes.Transparent;
            g.Children.Add(t); problem.Visibility = problem.Text == "" ? Visibility.Collapsed : Visibility.Visible;
        }
        void Listen() { problem.Text = ""; listens = true; Fill(); Next(); }
        void Next() => Keys.Record(k => {
            if (!listens) return;
            if (k.Key == 0x1B) { Stop(); return; }
            var why = k == taken() ? "You already use that one." : k.Problem;
            if (why != null) { problem.Text = why; Fill(); Next(); return; }
            problem.Text = ""; set(k); Stop();
        });
        void Stop() { if (listens) Keys.StopRecording(); listens = false; Fill(); }
        all.Unloaded += (_, _) => { if (listens) Stop(); }; Fill();
        return all;
    }

    /// Short leaves out the explanations, for narrow places.
    public static UIElement KeysCard(string title = "", bool isShort = false) => Live(() => Card(title,
        Row("Talk", isShort ? "" : "Hold, or tap twice for hands-free.", KeyPicker("Talk", () => C.TalkKey, k => Set(c => c.TalkKey = k), () => C.UsesLiteralKey ? C.LiteralKey : null)),
        Row("Literal", isShort ? "" : "Types exactly what you say. Optional.", H(14, C.UsesLiteralKey ? KeyPicker("Literal", () => C.LiteralKey, k => Set(c => c.LiteralKey = k), () => C.TalkKey) : null, Toggle("Use literal keys", C.UsesLiteralKey, on => Main.Post(() => Set(c => c.UsesLiteralKey = on)), C.UsesLiteralKey || C.LiteralKey != C.TalkKey)))), () => (C.UsesLiteralKey, C.TalkKey, C.LiteralKey));

    public static UIElement MicrophonePick() {
        var g = new Grid(); g.Children.Add(Lines("Microphone", C.Microphone, [("", "Same as my PC")], v => { }));
        // Asking Windows for them can take a moment.
        async void Fill() {
            var all = await Task.Run(AudioDevices.Inputs); List<(string, string)> o = [("", "Same as my PC"), .. all.Select(m => (m.Id, m.Name))]; if (C.Microphone != "" && !all.Any(m => m.Id == C.Microphone)) o.Add((C.Microphone, "Not connected"));
            g.Children.Clear(); g.Children.Add(Lines("Microphone", C.Microphone, [.. o], v => Set(c => c.Microphone = v)));
        }
        g.Loaded += (_, _) => Fill(); return g;
    }

    public static UIElement Status(Downloads.Status s, Action get, Action cancel, Action? remove = null) => s.Kind switch {
        Downloads.Kind.Missing => Quiet("Download", get),
        Downloads.Kind.Downloading => H(9, Bar(s.Progress, 72), T($"{Math.Floor(s.Progress * 100)}%", 13.5, Theme.Faint, align: TextAlignment.Right).Sized(38), Quiet("Cancel", cancel)),
        Downloads.Kind.Checking => T("Checking…", 14, Theme.Faint),
        Downloads.Kind.Ready => H(7, I("\uEC61", 15, Theme.Good), T("Ready"), remove == null ? null : Quiet("Remove", remove).At(5)),
        _ => H(9, Limit(T(s.Why, 12, Theme.Warn), 180), Quiet("Retry", get)),
    };
    private static TextBlock Limit(TextBlock t, double wide) { t.MaxWidth = wide; return t; }
    public static UIElement Status(Func<Downloads, Downloads.Status> which, Action get, Action cancel, Action? remove = null) => Live(() => Status(which(Downloads.Shared), get, cancel, remove), () => { var s = which(Downloads.Shared); return (s.Kind, Math.Floor(s.Progress * 200), s.Why); });

    public static UIElement SendItCard(string title = "Sending") => Live(() => {
        List<UIElement?> rows = [Switch("“Send it” sends it", C.SendIt, on => Set(c => c.SendIt = on), "Only at the very end of what you say."), Switch("“Enter” and “press enter” do too", C.PressesEnter, on => Set(c => c.PressesEnter = on))];
        if (C.SendIt || C.PressesEnter) {
            rows.Add(Pick("Works in", "", C.SendItEverywhere, [(true, "All apps"), (false, "Only apps I choose")], v => Set(c => c.SendItEverywhere = v)));
            if (!C.SendItEverywhere) { foreach (var id in C.SendItApps) rows.Add(Row(AppName(id), "", Quiet("Remove", () => Set(c => c.SendItApps.Remove(id))))); rows.Add(Row("Add an app", "", Quiet("Choose…", () => ChooseApp(a => { if (!C.SendItApps.Contains(a.Exe)) Set(c => c.SendItApps.Add(a.Exe)); })))); }
        }
        return Card(title, [.. rows]);
    }, () => (C.SendIt || C.PressesEnter, C.SendItEverywhere, C.SendItApps.Joined("|")));

    // MARK: Apps

    private static readonly Dictionary<string, string> names = new() { ["discord"] = "Discord", ["whatsapp"] = "WhatsApp", ["whatsapp.root"] = "WhatsApp", ["hxoutlook"] = "Mail", ["phoneexperiencehost"] = "Phone Link", ["telegram"] = "Telegram", ["outlook"] = "Outlook", ["olk"] = "Outlook (new)", ["msedge"] = "Edge", ["chrome"] = "Chrome", ["ms-teams"] = "Teams", ["code"] = "Visual Studio Code", ["winword"] = "Word" };
    public static string AppName(string exe) => names.TryGetValue(exe, out var n) ? n : Ui.Windows().FirstOrDefault(w => w.Exe == exe)?.Name is { Length: > 0 } open ? open : exe.Length > 0 ? char.ToUpperInvariant(exe[0]) + exe[1..] : exe;
    /// A list of the apps that are open, and a way to get to the others.
    public static void ChooseApp(Action<(string Exe, string Path)> done) {
        var m = new ContextMenu { HasDropShadow = false }; var me = System.IO.Path.GetFileNameWithoutExtension(Environment.ProcessPath)!.Low();
        foreach (var w in Ui.Windows().Where(w => w.Exe != "" && w.Exe != me).DistinctBy(w => w.Exe).OrderBy(w => AppName(w.Exe), StringComparer.OrdinalIgnoreCase).Take(14)) { var i = new MenuItem { Header = AppName(w.Exe).Replace("_", "__"), Icon = I("\uE737", 13) }; i.Click += (_, _) => done((w.Exe, w.Path)); m.Items.Add(i); }
        if (m.Items.Count > 0) m.Items.Add(new Separator());
        var other = new MenuItem { Header = "Another app…", Icon = I("\uE8E5", 13) }; other.Click += (_, _) => { var d = new Microsoft.Win32.OpenFileDialog { Title = "Choose an app", Filter = "Apps|*.exe;*.lnk", InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles) }; if (d.ShowDialog() == true) done((System.IO.Path.GetFileNameWithoutExtension(d.FileName).Low(), d.FileName)); }; m.Items.Add(other);
        m.Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint; m.IsOpen = true;
    }

    // MARK: Writing style

    public static UIElement StyleQuiz(Func<string> shown, Action<string> show, bool isNarrow = false) {
        var g = V(14); var body = new Grid();
        void Fill() {
            body.Children.Clear(); int i = C.Styles.FindIndex(s => s.Name == shown()); if (i < 0) return;
            var box = Field("Retype the sentence your way", C.Styles[i].Example, t => { if (C.Styles[i].Example != t) Set(c => c.Styles[i].Example = t); }, null, true); box.FontSize = 15; box.MinHeight = 78; box.AcceptsReturn = false; box.VerticalContentAlignment = Top;
            UIElement Try(string name, string text) => Quiet(name, () => box.Text = text);
            body.Children.Add(V(14, T(WritingStyle.Sentence, 14, Theme.Faint), box, H(8, Try("Proper", WritingStyle.Sentence), Try("Relaxed", WritingStyle.Relaxed), Try("all lowercase", WritingStyle.Lowercase)), Live(() => Learned(C.Styles[i]).At(0, 2), () => (C.Styles[i].Example, C.Styles[i].Short?.Count))));
        }
        g.Children.Add(Segments("Kind of app", shown(), C.Styles.Select(s => (s.Name, s.Name)).ToArray(), v => { show(v); Fill(); }, true, isNarrow ? null : ["\uE8BD", "\uE715", "\uE8A5"])); g.Children.Add(body); Fill();
        return g;
    }
    /// What iMutter noticed in the example.
    private static FrameworkElement Learned(WritingStyle s) {
        if (s.IsEmpty) return T("Retype the whole sentence so iMutter can learn from it.", 13, Theme.Faint);
        static UIElement One(string icon, string text, bool on = true) => H(8, I(icon, 11.5, on ? Theme.Ink : Theme.Faint).Sized(14), T(text, 13, on ? null : Theme.Faint));
        var g = new Tiles { Columns = 2, Gap = 7 }; foreach (var (name, on) in s.Learned) g.Children.Add(One(on ? "\uE73E" : "\uE738", name, on)); g.Children.Add(One("\uE823", "Times like " + s.ClockExample)); foreach (var (from, to) in s.Swaps.OrderBy(p => p.Key, StringComparer.Ordinal)) g.Children.Add(One("\uE72A", $"“{from}” becomes “{to}”"));
        return g;
    }

    private static readonly HashSet<string> usual = ["because", "I don’t know", "to be honest", "not gonna lie", "right now", "oh my god", "what the f***", "though", "by the way", "on my way"];
    /// Short ways to write common phrases. Tap one to use it, and change the short form if yours is different.
    public static UIElement Shorthand(Func<WritingStyle> style) {
        bool all = false; string search = ""; var list = new Stack { Gap = 12 }; var known = WritingStyle.Shorthand.Select(s => s.Long).ToHashSet(); Tap clear = null!, more = null!; var moreSlot = new Grid(); var clearSlot = new Grid(); TextBox box = null!;
        Dictionary<string, string> Now() => style().Short ?? []; void Put(Action<Dictionary<string, string>> change) { var n = new Dictionary<string, string>(Now()); change(n); Set(_ => style().Short = n.Count == 0 ? null : n); }
        List<(string, string)> Mine() => [.. Now().Where(p => !known.Contains(p.Key)).OrderBy(p => p.Key, StringComparer.Ordinal).Select(p => (p.Key, p.Value))];
        UIElement Tile(string longer, string shorter) {
            var g = new Grid(); void Draw() {
                g.Children.Clear(); bool on = Now().TryGetValue(longer, out var mine); var name = T(longer, 13); name.MaxHeight = 36; var left = new Tap(Box(Starts(Check(on, 16), name, 8), Brushes.Transparent), () => { Put(n => { if (on) n.Remove(longer); else n[longer] = shorter; }); Draw(); ClearNow(); }, $"{longer}, short form {mine ?? shorter}"); UIElement right;
                if (on) { var b = new TextBox { Text = mine, FontSize = 13.5, FontWeight = Semi, TextAlignment = TextAlignment.Right, Width = 54, MinHeight = 24, Template = bare }.Named("Short form of " + longer); b.TextChanged += (_, _) => Put(n => n[longer] = b.Text); right = b; } else right = T(shorter, 13.5, Theme.Faint, Semi);
                g.Children.Add(Box(Ends(left, right, 6), on ? Theme.Paper : Theme.Card, 11, new(11, 0, 11, 0), on ? Theme.Ink : Theme.Card, 1.5).Sized(tall: 42));
            }
            Draw(); return g;
        }
        Tiles Tiled(IEnumerable<(string, string)> some) { var t = new Tiles(); foreach (var (l, s) in some) t.Children.Add(Tile(l, s)); return t; }
        void ClearNow() { clearSlot.Children.Clear(); clearSlot.Children.Add(clear = Quiet("Clear", () => { Set(_ => style().Short = null); Fill(); }, isOn: Now().Count > 0)); }
        void Fill() {
            list.Children.Clear(); var full = Mine().Concat(WritingStyle.Shorthand.Select(s => (s.Long, s.Short))).ToList(); ClearNow();
            if (all) {
                var want = search.Trim().Replace("'", "’").Low(); int shown = 0;
                foreach (var (name, forms) in WritingStyle.ShorthandGroups.Select(g => (g.Name, g.Forms.Select(f => (f.Long, f.Short)).ToList())).Prepend(("Yours", Mine()))) { var found = forms.Where(f => want == "" || f.Item1.Low().Contains(want) || Now().GetValueOrDefault(f.Item1, f.Item2).Low().Contains(want)).ToList(); if (found.Count == 0) continue; shown++; list.Children.Add(V(8, T(name, 13, Theme.Faint, Semi), Tiled(found)).At(0, 4)); }
                if (shown == 0) list.Children.Add(T("Nothing matches. You can add it yourself below.", 13, Theme.Faint));
            } else { int left = Math.Max(0, 9 - Now().Count); list.Children.Add(Tiled(full.Where(f => Now().ContainsKey(f.Item1) || (usual.Contains(f.Item1) && left-- > 0)))); }
            moreSlot.Children.Clear(); moreSlot.Children.Add(more = Quiet(all ? "Show fewer" : $"Show all {full.Count}", () => { all = !all; search = ""; box.Text = ""; box.Visibility = all ? Visibility.Visible : Visibility.Collapsed; Fill(); }, icon: all ? "\uE70E" : "\uE70D")); more.HorizontalAlignment = Kit.Left;
        }
        box = Field($"Search {WritingStyle.Shorthand.Length} short forms", "", t => { search = t; Fill(); }); box.Visibility = Visibility.Collapsed;
        string phrase = "", brief = ""; TextBox a = null!, b = null!; void Add() { var (p, s) = (phrase.Trim(), brief.Trim()); if (p == "" || s == "") return; Put(n => n[p] = s); a.Text = b.Text = ""; Fill(); }
        a = Field("Your own phrase", "", t => phrase = t); b = Field("Short", "", t => brief = t, Add, wide: 90); Fill();
        return V(12, H(8, Quiet("Use the usual ones", () => { Put(n => { foreach (var (l, s) in WritingStyle.Shorthand) if (usual.Contains(l)) n.TryAdd(l, s); }); Fill(); }), clearSlot), box, list, moreSlot, Ends(a, H(8, I("\uE72A", 12, Theme.Faint), b, Quiet("Add", Add)), 8));
    }
    private static readonly ControlTemplate bare = (ControlTemplate)System.Windows.Markup.XamlReader.Parse("""<ControlTemplate TargetType="TextBox" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><ScrollViewer x:Name="PART_ContentHost" Focusable="False" VerticalAlignment="Center"/></ControlTemplate>""");

    // MARK: Sounds

    /// Every sound at once. Click one to hear it.
    public static UIElement SoundPicker() {
        List<Action> redo = [];
        UIElement Tile(Sounds s) {
            var g = new Grid(); void Draw() {
                g.Children.Clear(); bool on = C.Sounds == s; UIElement right; if (s == Sounds.Off) right = I("\uE74F", 15, Theme.Faint); else { var shape = Chime.Shape(s); right = H(2, [.. Enumerable.Range(0, 7).Select(i => (UIElement)Box(null, on ? Theme.Accent : Theme.Fade(Theme.Edge, 0.7), 1.25).Sized(2.5, 3 + 17 * shape[i * 4]))]); }
                var about = T(s.About(), 11.5, Theme.Faint, wraps: false); g.Children.Add(new Tap(Box(Ends(V(0, T(s.Name(), 14, null, Medium, false), about), right, 8), on ? Theme.Paper : Theme.Card, 12, new(12, 0, 12, 1), on ? Theme.Ink : Theme.Card, 1.5).Sized(tall: 50), () => { Set(c => c.Sounds = s); foreach (var r in redo) r(); Chime.Preview(s); if (s != Sounds.Off) SoundStage.Tell(); }, s.Name()));
            }
            Draw(); redo.Add(Draw); return g;
        }
        UIElement Group(string title, Sounds[] some) { var t = new Tiles(); foreach (var s in some) t.Children.Add(Tile(s)); return V(8, B(title, 16, Semi), t); }
        return V(18, Group("Softer", Names.Soft), Group("Brighter", Names.Bright), Tile(Sounds.Off));
    }
    public static UIElement MusicCard() => Card("", Switch("Mute my PC while I talk", C.MutesPc, on => Set(c => c.MutesPc = on)), Switch("Pause music too", C.PausesMusic, on => Set(c => c.PausesMusic = on)));

    /// How big the shape is, shown live on the real screen.
    public static UIElement SizeRow() { static UIElement Ring(double s) => Box(null, null, s / 2, null, Theme.Faint, 1.5).Sized(s, s); return Row("Size", "", H(11, Ring(9), Slide("Size", C.BubbleSize, 24, 90, v => Set(c => c.BubbleSize = v)), Ring(19))); }
    public static UIElement SidePick() => Live(() => Pick("Where", "Which side of the screen it comes out of.", C.Side, [(Side.Right, "Right"), (Side.Left, "Left"), (Side.Top, "Top")], v => Main.Post(() => Set(c => c.Side = v))), () => C.Side);
    public static readonly (int, string)[] UnloadTimes = [(1, "1 min"), (10, "10 min"), (60, "1 hour"), (0, "Never")];
    public static readonly (Keep, string)[] Keeps = [.. Enum.GetValues<Keep>().Select(k => (k, k.Name()))];
}
