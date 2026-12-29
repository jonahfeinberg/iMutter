using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using static iMutter.Kit;
namespace iMutter;

/// The icon by the clock and everything in its menu.
static class Tray {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] private struct Data {
        public int Size; public nint Window; public uint Id, Flags, Message; public nint Icon; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip; public uint State, Mask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info; public uint Version; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string Title; public uint InfoFlags; public Guid Guid; public nint Balloon;
    }
    [DllImport("shell32", CharSet = CharSet.Unicode)] private static extern bool Shell_NotifyIconW(uint what, ref Data d);
    [DllImport("user32", CharSet = CharSet.Unicode)] private static extern uint RegisterWindowMessageW(string name);
    [DllImport("user32")] private static extern nint CreateIconFromResourceEx(byte[] bits, uint size, bool isIcon, uint version, int x, int y, uint flags);
    [DllImport("user32")] private static extern bool DestroyIcon(nint icon);

    private static HwndSource? source; private static nint icon; private static uint again; private static DispatcherTimer? moving; private static double level; private static ContextMenu? menu;
    /// Runs when the menu opens. The setup guide uses it to see that the icon was found.
    public static Action? OnOpen;
    private static List<AudioDevices.Mic> microphones = [];

    public static void Begin() {
        source = new HwndSource(new HwndSourceParameters("iMutter tray") { Width = 0, Height = 0, WindowStyle = unchecked((int)0x80000000), ExtendedWindowStyle = 0x80 });
        again = RegisterWindowMessageW("TaskbarCreated"); source.AddHook(Heard);
        Draw(); Tell(0);
        Dictation.Shared.Changed += Watch;
        LookForMicrophones();
    }
    public static void End() { if (source == null) return; Tell(2); source.Dispose(); source = null; }
    private static async void LookForMicrophones() { try { microphones = await Task.Run(AudioDevices.Inputs); } catch { } }

    private static bool Tell(uint what) {
        if (source == null) return false;
        var d = new Data { Size = Marshal.SizeOf<Data>(), Window = source.Handle, Id = 1, Flags = 1 | 2 | 4 | 0x80, Message = 0x8001, Icon = icon, Tip = Dictation.Shared.IsActive ? "iMutter, listening" : "iMutter", Info = "", Title = "" };
        return Shell_NotifyIconW(what, ref d);
    }
    private static nint Heard(nint w, int id, nint wp, nint lp, ref bool done) {
        if (id == again) { Tell(0); return 0; }
        // Right after it's let go, so the menu doesn't close again with the same click.
        if (id == 0x8001 && (int)lp is 0x202 or 0x205) { done = true; Main.Post(Open); }
        return 0;
    }

    /// The bars move with the voice, like the big ones.
    private static void Watch() {
        if (!Main.Thread.CheckAccess()) { Main.Post(Watch); return; }
        if (!Dictation.Shared.IsActive) { if (moving != null) { moving.Stop(); moving = null; Draw(); } return; }
        if (moving != null) return;
        level = 0; moving = new DispatcherTimer(TimeSpan.FromMilliseconds(100), DispatcherPriority.Background, (_, _) => {
            double loud = Dictation.Shared.State == Dictation.Phase.Listening ? Dictation.Shared.Level : 0.1, now = Overlay.Now; level += (loud - level) * (loud > level ? 0.6 : 0.3);
            Draw(new[] { 0.62, 1, 0.84, 0.5 }.Select((most, i) => Math.Min(level * 1.25, 1) * most * (0.62 + 0.38 * Math.Sin(now * (7.3 + i * 1.7) + i * 1.9))).ToArray());
        }, Main.Thread); moving.Start();
    }
    public static void Draw(double[]? bars = null) {
        if (source == null) return;
        int size = Math.Max(16, Native.GetSystemMetrics(49)); var color = Theme.Registry("SystemUsesLightTheme") ? Brushes.White : Brushes.Black;
        var png = Art.Png(Art.Picture(size, (c, s) => Art.Small(c, s, color, bars))); var old = icon;
        icon = CreateIconFromResourceEx(png, (uint)png.Length, true, 0x30000, size, size, 0); Tell(1); if (old != 0) DestroyIcon(old);
    }

    // MARK: The menu

    private static readonly FontFamily glyphs = Theme.Icons;
    private static MenuItem Item(string title, string glyph, Action? act = null, bool isOn = false) {
        var i = new MenuItem { Header = title.Replace("_", "__"), Icon = I(glyph, 14), IsChecked = isOn }; if (act != null) i.Click += (_, _) => Main.Post(act); return i;
    }
    private static MenuItem Sub(string title, string glyph, IEnumerable<MenuItem> all) { var i = Item(title, glyph); foreach (var a in all) i.Items.Add(a); return i; }
    private static string Short(string s) { var line = s.Replace("\r", "").Replace('\n', ' '); return line.Length > 52 ? line.Prefix(50) + "…" : line; }

    public static ContextMenu Make() {
        var m = new ContextMenu { HasDropShadow = false }; var s = Settings.Shared; var c = s.Choices; var recent = History.Shared.Recent; void Line() => m.Items.Add(new Separator());
        if (!AudioDevices.IsAllowed || !Downloads.Shared.IsReady && !Downloads.Shared.IsDownloading) { m.Items.Add(Item("Finish setting up…", "\uE7BA", () => SetupWindow.Show(c.DidSetup))); Line(); }
        if (Updates.Shared.Found is { } f) { m.Items.Add(Item($"Update to {f.Version}…", "\uE896", Updates.Shared.Open)); Line(); }
        m.Items.Add(Sub("Microphone", "\uE720", microphones.Select(x => Item(x.Name, Glyph(x.Name), () => s.Change(n => n.Microphone = x.Id), c.Microphone == x.Id)).Prepend(Item("Same as my PC", "\uE7F8", () => s.Change(n => n.Microphone = ""), c.Microphone == ""))));
        m.Items.Add(Sub("Writing style", "\uE70F", c.Styles.Select(x => Item(x.Name, x.Name == "Texting" ? "\uE8BD" : x.Name == "Email" ? "\uE715" : "\uE8A5", () => s.Change(n => n.OtherStyle = x.Name), c.OtherStyle == x.Name))));
        m.Items.Add(Item("Literal mode", "\uE8D2", () => s.Change(n => n.Literal = !n.Literal), c.Literal)); Line();
        var list = recent.Take(10).Select(r => Item(Short(r.Text), "\uE8C8", () => Clip.Write(r.Text))).ToList(); if (list.Count == 0) { var none = Item("Nothing yet", ""); none.IsEnabled = false; list.Add(none); }
        m.Items.Add(Sub("Recent (click to copy)", "\uE823", list));
        if (recent.FirstOrDefault() is { } last) m.Items.Add(Item("That was wrong…", "\uE7BA", () => WrongWindow.Show(last)));
        foreach (var t in Timers.Shared.Items.Take(6)) m.Items.Add(Item(t.IsReminder ? $"{t.Title}, {When.Write(t.Date).Low()}" : $"{t.Title}, {Timers.Left(t)} left (click to stop)", t.IsReminder ? "\uEA8F" : "\uE916", () => Timers.Shared.Remove(t.Id)));
        if (Transcriber.Shared.IsWorking) m.Items.Add(Item("Stop transcribing", "\uE71A", Transcriber.Shared.Stop));
        m.Items.Add(Item("Transcribe a file or link…", "\uE8D6", Transcriber.Open)); Line();
        m.Items.Add(Item("Settings…", "\uE713", () => SettingsWindow.Show()));
        if (Updates.Shared.Found == null) m.Items.Add(Item("Check for updates…", "\uE896", Updates.Shared.CheckNow));
        m.Items.Add(Item("Restart", "\uE72C", Main.Restart)); m.Items.Add(Item("Quit iMutter", "\uE7E8", Main.Quit));
        return m;
    }
    private static string Glyph(string microphone) { var n = microphone.Low(); return n.Contains("head") || n.Contains("buds") || n.Contains("airpod") || n.Contains("beats") ? "\uE7F6" : n.Contains("webcam") || n.Contains("cam") ? "\uE8B8" : "\uE720"; }

    private static void Open() {
        if (menu?.IsOpen == true) { menu.IsOpen = false; return; }
        LookForMicrophones(); OnOpen?.Invoke();
        menu = Make(); menu.Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint; menu.IsOpen = true;
        // Without this, a click somewhere else wouldn't close it.
        if (PresentationSource.FromVisual(menu) is HwndSource h) Native.SetForegroundWindow(h.Handle);
    }
}

/// "That was wrong": the person fixes the words, and it's saved to a file.
static class WrongWindow {
    private static AppWindow? window;
    public static void Show(Dictated item, string? wanted = null) { window?.Close(); window = Make(item, wanted); window.Front(); }
    public static AppWindow Make(Dictated item, string? start = null) {
        // The ones somebody ticked or unticked, by what was heard. The rest are only ticked if they sound alike.
        Dictionary<string, bool> picked = []; var wanted = start ?? item.Text; AppWindow w = null!;
        bool Remembers(KnownPhrase p) => picked.TryGetValue(p.Heard, out var b) ? b : Phrases.WasMisheard(p, item.Raw);
        var list = new Stack { Gap = 7 };
        void Fill() {
            list.Children.Clear(); var all = Phrases.Changes(item.Text, wanted); if (all.Count == 0) return;
            list.Children.Add(T("Remember from now on", 13, null, Semi));
            var rows = new Stack { Gap = 6 }; foreach (var p in all) rows.Children.Add(Tick($"“{p.Heard}” is “{p.Meant}”", Remembers(p), on => picked[p.Heard] = on));
            list.Children.Add(new Scroller { Content = rows, MaxHeight = 84 });
        }
        var box = Field("", wanted, t => { wanted = t; Fill(); }, null, true); box.VerticalContentAlignment = Top; box.VerticalScrollBarVisibility = ScrollBarVisibility.Auto; box.Named("What it should have been");
        Fill();
        var heard = T($"iMutter heard: “{item.Raw}”", 14, Theme.Faint); heard.MaxHeight = 76; heard.TextTrimming = TextTrimming.CharacterEllipsis;
        var buttons = H(8, Quiet("Cancel", () => w.Close(), false), Quiet("Save and show file", () => { Save(item, wanted, Remembers); w.Close(); Shell.Reveal(Paths.Mistakes); }, false), Big("Save", () => { Save(item, wanted, Remembers); w.Close(); }, true)).Put(Right);
        var under = V(12, list, T("This is saved to a text file on your PC, including what you said. Nothing is sent. If you’d like to help fix iMutter, remove anything private and email the file to jonah@jonahfeinberg.com.", 12, Theme.Faint), buttons);
        var top = V(12, B("What should it have been?", 24), heard); var all = new DockPanel { Margin = new(22, 40, 22, 22) }; DockPanel.SetDock(top, Dock.Top); DockPanel.SetDock(under, Dock.Bottom); under.At(0, 12); all.Children.Add(top); all.Children.Add(under); all.Children.Add(box.At(0, 12));
        w = new AppWindow("That was wrong", 520, 500, all); w.MinWidth = 440; w.MinHeight = 420; w.KeyDown += (_, e) => { if (e.Key == Key.Escape) w.Close(); };
        return w;
    }
    public static UIElement Tick(string text, bool on, Action<bool> set) {
        var g = new Grid(); void Fill() { g.Children.Clear(); g.Children.Add(Starts(Box(on ? I("\uE73E", 11, Theme.Paper) : null, on ? Theme.Ink : null, 5, null, on ? Theme.Ink : Theme.Edge, 1.2).Sized(18, 18), T(text, 13.5), 9)); }
        Fill(); return new Tap(Box(g, Brushes.Transparent), () => { on = !on; Fill(); set(on); }, text);
    }
    private static void Save(Dictated item, string wanted, Func<KnownPhrase, bool> remembers) {
        History.Shared.Report(item, wanted);
        var names = Learning.Fixes(item.Text, wanted); var kept = Phrases.Changes(item.Text, wanted).Where(remembers).ToList();
        Settings.Shared.Change(c => {
            foreach (var one in kept) {
                // A name goes with the other names, so it also works when it sounds a little different.
                if (names.Any(n => n.Heard.Low() == one.Heard.Low() && n.Meant == one.Meant)) { if (c.Words.FirstOrDefault(w => w.Word == one.Meant) is { } had) { if (!had.HeardAs.Contains(one.Heard)) had.HeardAs.Add(one.Heard); } else c.Words.Add(new() { Word = one.Meant, HeardAs = [one.Heard], Learned = true }); } else c.Phrases = Phrases.Add(one, c.Phrases);
            }
        });
        if (kept.Count > 0) Dictation.Shared.Say(kept.Count == 1 ? $"Got it: “{kept[0].Meant}”" : "Got it. iMutter will remember those.");
    }
}
