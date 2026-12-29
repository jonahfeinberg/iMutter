using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
namespace iMutter;

/// The small windows that float over everything: the black shape, the glint, and the one that notices files being dragged.
static class Overlay {
    /// A window without a frame that never takes the keyboard.
    private sealed class Float : Window {
        public nint Handle; private readonly bool passes;
        public Float(UIElement content, bool passes) {
            this.passes = passes; Content = content; WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = null; ShowInTaskbar = false; ShowActivated = false; Topmost = true; ResizeMode = ResizeMode.NoResize; Focusable = false; Title = "iMutter"; Left = -4000; Top = 0; Width = Height = 10; UseLayoutRounding = false;
            Handle = new WindowInteropHelper(this).EnsureHandle();
        }
        protected override void OnSourceInitialized(EventArgs e) {
            base.OnSourceInitialized(e); var h = new WindowInteropHelper(this).Handle;
            Native.SetWindowLongPtrW(h, -20, Native.GetWindowLongPtrW(h, -20) | 0x08000000 | 0x80 | (passes ? 0x20 : 0));
            // A click on it leaves the keyboard where it was.
            HwndSource.FromHwnd(h).AddHook((nint _, int id, nint _, nint _, ref bool done) => { if (id == 0x21) { done = true; return 3; } return 0; });
        }
        public void Place(Native.Rect r) { Native.SetWindowPos(Handle, -1, r.Left, r.Top, r.Width, r.Height, 0x0210); }
    }

    private static Float? window, catcher, glint; private static readonly EdgeCard card = new();
    public static EdgeCard Card => card;
    private static CancellationTokenSource? hiding; private static DispatcherTimer? timer;
    private static bool isReady, isPreviewing, isCatching; private static Uri? offer;

    /// The mouse is on the black part.
    public static bool IsOver => window?.IsVisible == true && card.IsOn && card.IsOver;
    public static bool IsOut => window?.IsVisible == true && card.IsOn;
    /// Shows the real one while its settings are open.
    public static bool IsPreviewing { get => isPreviewing; set { if (isPreviewing == value) return; isPreviewing = value; Update(); } }
    /// Never over other apps. The window can still be open behind them.
    private static bool ShowsExample => isPreviewing && (PretendsFront || Main.IsFront);
    public static bool PretendsFront;
    /// For checks.
    public static bool IsOffering => offer != null;
    public static Native.Point ButtonSpot { get { var s = Screen(); double k = s.Scale; Native.GetWindowRect(window!.Handle, out var r); var f = card.Frame; return new() { X = r.Left + (int)((f.X + f.Width / 2) * k), Y = r.Top + (int)((f.Bottom - 26 * EdgeCard.ZoomOf(card.Size)) * k) }; } }
    public static Native.Point Spot { get { var s = Screen(); double k = s.Scale; Native.GetWindowRect(window!.Handle, out var r); var f = card.Frame; return new() { X = r.Left + (int)((f.X + f.Width / 2) * k), Y = r.Top + (int)((f.Y + 18) * k) }; } }

    public static void Begin() {
        window = new Float(card, false); card.Level = () => {
            var d = Dictation.Shared; if (d.State == Dictation.Phase.Listening) return d.Level;
            if (d.State != Dictation.Phase.Idle || !isPreviewing) return 0.12;
            return Talk(Now);
        };
        card.Open = Open; card.Act = PressButton;
        glint = new Float(new System.Windows.Controls.Grid(), true);
        catcher = new Float(new System.Windows.Controls.Border { Background = new SolidColorBrush(Color.FromArgb(1, 0, 0, 0)) }, false);
        foreach (var w in new[] { window, catcher }) Drops.Attach(w);
        Keys.IsOurs = p => { var r = spot; return IsShown && p.X >= r.Left && p.X < r.Right && p.Y >= r.Top && p.Y < r.Bottom; };
        isReady = true;
        Dictation.Shared.OnShimmer = all => { foreach (var s in all) Shine(s); };
        Dictation.Shared.Changed += Update; Settings.Shared.Changed += Update;
        Main.App.Activated += (_, _) => { if (isPreviewing) Update(); }; Main.App.Deactivated += (_, _) => { if (isPreviewing) Update(); };
        window.DpiChanged += (_, _) => Main.Post(() => { if (card.IsOn) Place(); });
        timer = new DispatcherTimer(TimeSpan.FromMilliseconds(80), DispatcherPriority.Background, (_, _) => Look(), Main.Thread); timer.Start();
        Update();
    }
    public static double Now => Environment.TickCount64 / 1000.0;
    /// Bars that move as if someone's talking.
    public static double Talk(double n) => 0.42 + 0.3 * Math.Sin(n * 5.1) * Math.Sin(n * 2.3) + 0.12 * Math.Sin(n * 9.7);
    private static Native.Rect spot; private static volatile bool IsShown;

    // MARK: Where it goes

    /// The screen the person's working on.
    private static (Native.Rect All, Native.Rect Work, double Scale) Screen() {
        var m = Native.MonitorFromWindow(Native.GetForegroundWindow(), 1); var i = new Native.MonitorInfo { Size = System.Runtime.InteropServices.Marshal.SizeOf<Native.MonitorInfo>() }; Native.GetMonitorInfoW(m, ref i);
        return (i.All, i.Work, Native.GetDpiForMonitor(m, 0, out var x, out _) == 0 && x > 0 ? x / 96.0 : 1);
    }
    private static double Size => Math.Clamp(Settings.Shared.Choices.BubbleSize, 24, 90);
    /// Room for the shape with as many words as it can have.
    private static (double Wide, double Tall) Room(double size) { double z = EdgeCard.ZoomOf(size); return (90 + 240 * z, 60 + 270 * z + size); }
    private static Native.Rect Frame(double most) {
        var (all, work, k) = Screen(); var (wide, tall) = Room(most); int w = (int)Math.Round(wide * k), h = (int)Math.Round(tall * k), middle = (int)((all.Top + all.Bottom) / 2.0 - (50 + Size * 0.31) * k);
        var side = Settings.Shared.Choices.Side; int x = side == Side.Right ? work.Right - w : side == Side.Left ? work.Left : (all.Left + all.Right - w) / 2, y = side == Side.Top ? work.Top : Math.Max(all.Top, middle);
        return new() { Left = x, Top = y, Right = x + w, Bottom = y + h };
    }
    private static void Place() {
        // One size for the window while the shape's is changing. Otherwise it falls behind the edge.
        window!.Place(Frame(isPreviewing ? 90 : Size)); Note();
    }
    private static void Note() {
        IsShown = window!.IsVisible && card.IsOn; if (!IsShown) return;
        Native.GetWindowRect(window.Handle, out var r); double k = VisualTreeHelper.GetDpi(window).DpiScaleX; var f = card.Frame;
        spot = new() { Left = r.Left + (int)(f.Left * k), Top = r.Top + (int)(f.Top * k), Right = r.Left + (int)(f.Right * k), Bottom = r.Top + (int)(f.Bottom * k) };
    }

    private static async void Update() {
        if (!isReady) return;
        if (!Main.Thread.CheckAccess()) { Main.Post(Update); return; }
        var c = Settings.Shared.Choices; var d = Dictation.Shared; bool rests = d.State == Dictation.Phase.Idle, catches = isCatching && rests, offers = offer != null && !catches && rests && d.Note == null, previews = ShowsExample && !catches && !offers && rests && d.Note == null;
        // Messages still show with the shape turned off, because some of them need an answer.
        bool on = catches || offers || d.Note != null || (c.ShowsBubble && (!rests || previews));
        if (!on) {
            if (!card.IsOn && hiding != null) return;
            card.IsOn = card.IsOver = false; IsShown = false; card.Wake(); hiding?.Cancel(); var mine = hiding = new();
            try { await Task.Delay(600, mine.Token); } catch { return; }
            window!.Hide(); (card.Words, card.Title, card.Button, card.IsError) = ("", "", null, false);
            return;
        }
        hiding?.Cancel(); hiding = null;
        (card.Side, card.Size, card.Top) = (c.Side, Size, c.Side == Side.Top ? 0 : 40);
        card.IsError = d.State == Dictation.Phase.Error;
        if (catches) (card.Title, card.Words, card.Button, card.ShowsEnd) = ("", "Drop it to transcribe", null, false);
        else if (d.Note is { } n) (card.Title, card.Words, card.Button, card.ShowsEnd) = (n.Title, n.Text, n.Button, false);
        else if (offers) (card.Title, card.Words, card.Button, card.ShowsEnd) = ("", "", "Transcribe this video", false);
        else if (previews) (card.Title, card.Words, card.Button, card.ShowsEnd) = ("", "See you Thursday.", null, true);
        else (card.Title, card.Words, card.Button, card.ShowsEnd) = (d.Heading, d.Caption, null, true);
        // Only when it comes out, so it doesn't hop to another screen in the middle of a sentence.
        if (!card.IsOn || previews) { if (!window!.IsVisible) window.Show(); Place(); }
        card.IsOn = true; card.Wake();
    }

    /// The black shape was clicked.
    private static void Open() {
        if (SetupWindow.IsOpen) { SetupWindow.ClickedShape(); return; }
        // Someone who's talking keeps typing where they were, so the window only shows up.
        SettingsWindow.Show(quietly: Dictation.Shared.IsActive);
    }
    /// The button on the shape, for whatever it's showing.
    private static void PressButton() {
        if (offer is not { } page || Dictation.Shared.Note != null) { Dictation.Shared.PressNote(); return; }
        offer = null; Update(); Transcriber.Shared.Show(page.AbsoluteUri);
    }

    // MARK: Looking at the mouse

    private static DateTime? leftAt, pushedAt; private static bool isAsking;
    private static Native.Point press; private static bool wasHeld, gaveUp; private static DateTime? probing; private static bool? isLink; private static DateTime? letGo;

    private static void Look() {
        if (!Native.GetCursorPos(out var p)) return;
        Note();
        bool held = Native.GetAsyncKeyState(Native.GetSystemMetrics(23) != 0 ? 2 : 1) < 0;
        if (held && !wasHeld) { press = p; gaveUp = false; probing = null; isLink = null; letGo = null; }
        if (!held && wasHeld) letGo = DateTime.Now;
        wasHeld = held;
        if (held) Dragging(p);
        else if (letGo is { } at) { // The drop itself comes a moment after the button.
            if ((DateTime.Now - at).TotalMilliseconds > 250) { letGo = null; EndCatching(); }
        } else Passing(p);
        CheckOffer(p);
    }

    /// Something may be on its way to the side. Windows doesn't say what's being dragged until it's over one of our windows, so an invisible one asks once.
    private static void Dragging(Native.Point p) {
        if (gaveUp || Dictation.Shared.State != Dictation.Phase.Idle || !isReady) { if (isCatching || catcher!.IsVisible) EndCatching(); return; }
        if (Math.Abs(p.X - press.X) + Math.Abs(p.Y - press.Y) < 12) return;
        var (_, _, k) = Screen(); var f = Frame(Size); var side = Settings.Shared.Choices.Side;
        // It comes out when the file gets close, and stays until it's clearly gone. People drag links around for other reasons, so those have to come closer.
        var (away, along) = isLink == true ? isCatching ? (360, 80) : (side == Side.Top ? 110 : 170, 0) : isCatching ? (580, 200) : (470, 110);
        int a = (int)(away * k), l = (int)(along * k), more = (int)(100 * k);
        var area = side switch { Side.Right => new Native.Rect { Left = f.Right - a, Right = f.Right + more, Top = f.Top - l, Bottom = f.Bottom + l }, Side.Left => new() { Left = f.Left - more, Right = f.Left + a, Top = f.Top - l, Bottom = f.Bottom + l }, _ => new() { Left = f.Left - l, Right = f.Right + l, Top = f.Top - more, Bottom = f.Top + a } };
        bool isNear = p.X >= area.Left && p.X < area.Right && p.Y >= area.Top && p.Y < area.Bottom;
        if (isLink == null) {
            if (!isNear) { if (catcher!.IsVisible) catcher.Hide(); return; }
            probing ??= DateTime.Now;
            // Not a drag that other apps hear about: a slider, or text being selected.
            if ((DateTime.Now - probing.Value).TotalSeconds > 1.5) { gaveUp = true; catcher!.Hide(); return; }
            Ask(new() { Left = p.X - (int)(90 * k), Top = p.Y - (int)(90 * k), Right = p.X + (int)(90 * k), Bottom = p.Y + (int)(90 * k) });
            return;
        }
        if (isNear != isCatching) { isCatching = isNear; if (isNear) offer = null; Update(); }
        // The whole side catches it, so nobody has to aim.
        if (isNear) Ask(f); else catcher!.Hide();
    }
    private static void Ask(Native.Rect r) { if (!catcher!.IsVisible) catcher.Show(); catcher.Place(r); if (window!.IsVisible) Native.SetWindowPos(window.Handle, -1, 0, 0, 0, 0, 0x0213); }
    /// What's being dragged, once a window of ours has seen it.
    public static void Dragged(string? file, Uri? link) { if (file == null && link == null) { gaveUp = true; EndCatching(); } else isLink = file == null; }
    public static void Hover(bool over) { card.IsOver = over && isCatching; card.Wake(); }
    public static void EndCatching() { catcher!.Hide(); isLink = null; card.IsOver = false; if (isCatching) { isCatching = false; Update(); } }

    /// Pushing the mouse against the side, where the shape comes out, brings it out if there's a video open.
    private static async void Passing(Native.Point p) {
        if (!IsPushing(p)) { pushedAt = null; return; }
        pushedAt ??= DateTime.Now;
        // Not when the mouse only touches it on the way somewhere.
        if ((DateTime.Now - pushedAt.Value).TotalMilliseconds < 220 || isAsking || offer != null || isCatching || ShowsExample || !Settings.Shared.Choices.ShowsBubble || Dictation.Shared.State != Dictation.Phase.Idle || Dictation.Shared.Note != null || (SetupWindow.IsOpen && SetupWindow.Now != SetupWindow.Step.Catching)) return;
        if (Ui.Front is not { } front || !Ui.IsBrowser(front.Exe)) return;
        isAsking = true;
        try { var page = await Tabs.Address(front.Handle); Native.GetCursorPos(out p); if (page != null && Links.IsVideo(page) && IsPushing(p) && Dictation.Shared.State == Dictation.Phase.Idle) { leftAt = null; offer = page; Update(); } } catch (Exception e) { Main.Report(e); } finally { isAsking = false; pushedAt = DateTime.Now; }
    }
    private static bool IsPushing(Native.Point p) {
        var (all, _, k) = Screen(); var f = Frame(Size); int top = f.Top + (int)(40 * k), low = top + (int)((Size * 0.62 + 80) * k);
        return Settings.Shared.Choices.Side switch { Side.Right => p.X >= all.Right - 2 && p.X < all.Right && p.Y > top && p.Y < low, Side.Left => p.X <= all.Left + 1 && p.X >= all.Left && p.Y > top && p.Y < low, _ => p.Y <= all.Top + 1 && p.Y >= all.Top && Math.Abs(p.X - (all.Left + all.Right) / 2) < 100 * k };
    }
    /// Goes back in once the mouse has been away for a moment.
    private static void CheckOffer(Native.Point p) {
        if (offer == null) return;
        var r = spot; if ((p.X > r.Left - 40 && p.X < r.Right + 40 && p.Y > r.Top - 40 && p.Y < r.Bottom + 40) || IsPushing(p)) { leftAt = null; return; }
        leftAt ??= DateTime.Now; if ((DateTime.Now - leftAt.Value).TotalSeconds > 0.45) { offer = null; Update(); }
    }

    /// A soft glint over words that were just changed.
    private static async void Shine(Spot s) {
        if (glint == null || s.Width is <= 2 or >= 3200 || s.Height >= 800 || Theme.IsCalm) return;
        Color C(byte a, int v) { var c = Theme.Hex(v); c.A = a; return c; }
        var move = new TranslateTransform(-1.1, 0);
        var b = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(0.6, 0), RelativeTransform = move, GradientStops = [new(C(0, 0x32ADE6), 0), new(C(90, 0x32ADE6), 0.3), new(C(166, 0xFFFFFF), 0.5), new(C(76, 0xAF52DE), 0.7), new(C(0, 0xAF52DE), 1)] };
        glint.Content = new System.Windows.Controls.Border { CornerRadius = new(5), Background = b };
        glint.Show(); glint.Place(new() { Left = (int)s.X - 4, Top = (int)s.Y - 2, Right = (int)(s.X + s.Width) + 4, Bottom = (int)(s.Y + s.Height) + 2 });
        move.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(-0.65, 1.05, TimeSpan.FromSeconds(0.6)) { EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } });
        await Task.Delay(750); glint.Hide();
    }
}

/// Files and links that are dropped on a window of ours.
static class Drops {
    /// The file or link in it, if iMutter can do something with it.
    public static (string? File, Uri? Link) Find(IDataObject data) {
        try {
            if (data.GetDataPresent(DataFormats.FileDrop) && data.GetData(DataFormats.FileDrop) is string[] files) { var f = files.FirstOrDefault(Links.IsMedia); if (f != null) return (f, null); if (files.Length > 0) return default; }
            foreach (var (kind, code) in new[] { ("UniformResourceLocatorW", System.Text.Encoding.Unicode), ("UniformResourceLocator", System.Text.Encoding.Latin1) })
                if (data.GetDataPresent(kind) && data.GetData(kind) is MemoryStream m && Uri.TryCreate(code.GetString(m.ToArray()).Split('\0')[0], UriKind.Absolute, out var u) && u.Scheme is "http" or "https" && u!.Host != "") return (null, u);
        } catch { }
        return default;
    }
    public static void Attach(UIElement e, bool isPage = false) {
        e.AllowDrop = true;
        void Over(object s, DragEventArgs d) { var (f, l) = Find(d.Data); if (!isPage) Overlay.Dragged(f, l); d.Effects = f == null && l == null ? DragDropEffects.None : (d.AllowedEffects & DragDropEffects.Copy) != 0 ? DragDropEffects.Copy : d.AllowedEffects & DragDropEffects.Link; d.Handled = true; if (!isPage) Overlay.Hover(f != null || l != null); }
        e.DragEnter += Over; e.DragOver += Over; e.DragLeave += (_, _) => { if (!isPage) Overlay.Hover(false); };
        e.Drop += (_, d) => { d.Handled = true; var (f, l) = Find(d.Data); if (!isPage) Overlay.EndCatching(); if (f != null) Main.Post(() => Transcriber.Shared.ShowFile(f)); else if (l != null) Main.Post(() => Transcriber.Shared.Show(l.AbsoluteUri)); };
    }
}
