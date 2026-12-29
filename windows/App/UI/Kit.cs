using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Animation;
using Microsoft.Win32;
namespace iMutter;

/// Colors that follow light and dark, and the letters.
static class Theme {
    private sealed class Tone : DependencyObject { public static readonly DependencyProperty ColorProperty = DependencyProperty.Register("Color", typeof(Color), typeof(Tone)); }
    private static readonly List<(Tone Tone, int Light, int Dark)> all = [];
    /// Windows locks plain brushes once they're shared. One that follows something else can still change.
    private static SolidColorBrush Pair(int light, int dark) { var t = new Tone(); t.SetValue(Tone.ColorProperty, Hex(light)); all.Add((t, light, dark)); var b = new SolidColorBrush(); BindingOperations.SetBinding(b, SolidColorBrush.ColorProperty, new Binding("Color") { Source = t }); return b; }
    public static Color Hex(int v) => Color.FromRgb((byte)(v >> 16), (byte)(v >> 8), (byte)v);
    /// The one color. For things that are on, or that just changed.
    public static readonly SolidColorBrush Accent = Pair(0x2459F5, 0x4A78FF), AccentText = Pair(0x2459F5, 0x9DB7FF), Ink = Pair(0x000000, 0xF5F5F7), Faint = Pair(0x5A5A62, 0xB4B4BD);
    public static readonly SolidColorBrush MarkFill = Pair(0xEBEBEE, 0x35353B), MarkHover = Pair(0xDFDFE3, 0x43434A), Track = Pair(0xE9E9EC, 0x111113), Raised = Pair(0xFFFFFF, 0x4A4A52), Edge = Pair(0x8A8A93, 0x85858F);
    public static readonly SolidColorBrush Paper = Pair(0xFFFFFF, 0x1A1A1D), Card = Pair(0xF4F4F6, 0x26262A), Field = Pair(0xFFFFFF, 0x1A1A1D), Line = Pair(0xE3E3E6, 0x3A3A40), Warn = Pair(0xC4251B, 0xFF9A90), Good = Pair(0x1F9D55, 0x4CC38A);
    /// Pictures of the app in use: what's behind them, what's on them, and the paper in them.
    public static readonly SolidColorBrush Scene = Pair(0xF1F1F3, 0x29292D), Deep = Pair(0x000000, 0xF5F5F7), Leaf = Pair(0xFFFFFF, 0x3D3D44);
    public static readonly FontFamily Plain = new("Segoe UI"), Icons = new("Segoe Fluent Icons, Segoe MDL2 Assets"), Brand = new(new Uri("pack://application:,,,/"), "./Assets/fonts/#Funnel Display, Segoe UI");
    public static bool IsDark { get; private set; }
    /// For checks.
    public static Look? Pretend;
    public static event Action? Changed;

    /// Fades a color without losing its light and dark.
    public static Brush Fade(SolidColorBrush b, double o) { var n = new SolidColorBrush { Opacity = o }; BindingOperations.SetBinding(n, SolidColorBrush.ColorProperty, new Binding("Color") { Source = b }); return n; }

    public static void Begin() {
        Main.App.Resources = (ResourceDictionary)XamlReader.Parse(Kit.Styles);
        Main.App.Resources["Ink"] = Ink; Main.App.Resources["Faint"] = Faint; Main.App.Resources["Paper"] = Paper; Main.App.Resources["Line"] = Line; Main.App.Resources["Accent"] = Accent; Main.App.Resources["MarkFill"] = MarkFill; Main.App.Resources["Edge"] = Edge; Main.App.Resources["Track"] = Track; Main.App.Resources["Leaf"] = Leaf;
        Update();
        Settings.Shared.Changed += Update;
        SystemEvents.UserPreferenceChanged += (_, e) => { if (e.Category is UserPreferenceCategory.General or UserPreferenceCategory.VisualStyle) Main.Post(() => { Update(); Tray.Draw(); }); };
    }
    public static bool Registry(string name) { try { using var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"); return k?.GetValue(name) is 0; } catch { return false; } }
    public static void Update() {
        var look = Pretend ?? Settings.Shared.Choices.Look; bool dark = look == Look.Dark || (look == Look.System && Registry("AppsUseLightTheme"));
        if (dark == IsDark) return;
        IsDark = dark;
        foreach (var (t, l, d) in all) t.SetValue(Tone.ColorProperty, Hex(dark ? d : l));
        foreach (Window w in Main.App.Windows) AppWindow.Shade(w);
        Changed?.Invoke();
    }
    /// People who turned off animations in Windows get still pictures.
    public static bool IsCalm => !(Moves ?? SystemParameters.ClientAreaAnimation);
    /// For checks.
    public static bool? Moves;
}

/// Puts things next to each other or under each other, with the same gap between them.
sealed class Stack : Panel {
    public double Gap; public bool IsRow; public VerticalAlignment Middle = VerticalAlignment.Center;
    private IEnumerable<UIElement> Shown => InternalChildren.Cast<UIElement>().Where(c => c.Visibility != Visibility.Collapsed);
    protected override Size MeasureOverride(Size room) {
        double along = 0, across = 0; bool first = true;
        foreach (var c in Shown) {
            if (!first) along += Gap; first = false;
            c.Measure(IsRow ? new(Math.Max(0, room.Width - along), room.Height) : new(room.Width, double.PositiveInfinity));
            along += IsRow ? c.DesiredSize.Width : c.DesiredSize.Height; across = Math.Max(across, IsRow ? c.DesiredSize.Height : c.DesiredSize.Width);
        }
        return IsRow ? new(along, across) : new(across, along);
    }
    protected override Size ArrangeOverride(Size size) {
        double at = 0;
        foreach (var c in Shown) {
            var d = c.DesiredSize;
            if (IsRow) { double y = Middle == VerticalAlignment.Center ? (size.Height - d.Height) / 2 : Middle == VerticalAlignment.Bottom ? size.Height - d.Height : 0; c.Arrange(new(at, Math.Max(0, y), d.Width, Middle == VerticalAlignment.Stretch ? size.Height : d.Height)); at += d.Width + Gap; } else { c.Arrange(new(0, at, size.Width, d.Height)); at += d.Height + Gap; }
        }
        return size;
    }
}

/// As many equal columns as fit.
sealed class Tiles : Panel {
    public double Least = 184, Gap = 8; public int Columns;
    private int Count(double wide) => Columns > 0 ? Columns : Math.Max(1, (int)((wide + Gap) / (Least + Gap)));
    protected override Size MeasureOverride(Size room) {
        double wide = double.IsInfinity(room.Width) ? 560 : room.Width; int n = Count(wide); double each = (wide - Gap * (n - 1)) / n, tall = 0, row = 0;
        for (int i = 0; i < InternalChildren.Count; i++) { if (i % n == 0 && i > 0) { tall += row + Gap; row = 0; } InternalChildren[i].Measure(new(each, double.PositiveInfinity)); row = Math.Max(row, InternalChildren[i].DesiredSize.Height); }
        return new(wide, tall + row);
    }
    protected override Size ArrangeOverride(Size size) {
        int n = Count(size.Width); double each = (size.Width - Gap * (n - 1)) / n, y = 0;
        for (int i = 0; i < InternalChildren.Count; i += n) { double row = 0; for (int k = i; k < Math.Min(i + n, InternalChildren.Count); k++) row = Math.Max(row, InternalChildren[k].DesiredSize.Height); for (int k = i; k < Math.Min(i + n, InternalChildren.Count); k++) InternalChildren[k].Arrange(new((k - i) * (each + Gap), y, each, row)); y += row + Gap; }
        return size;
    }
}

/// Something that's made again when what it shows has changed.
sealed class Live : ContentControl {
    private readonly Func<UIElement?> make; private readonly Func<object?>? key; private object? last; private bool isMade; private readonly Action look;
    public Live(Func<UIElement?> make, Func<object?>? key = null) {
        this.make = make; this.key = key; Focusable = false; IsTabStop = false; HorizontalContentAlignment = HorizontalAlignment.Stretch; VerticalContentAlignment = VerticalAlignment.Stretch;
        look = () => { if (Dispatcher.CheckAccess()) Look(); else Main.Post(Look); };
        Look();
        Loaded += (_, _) => { Off(); On(); Look(); }; Unloaded += (_, _) => Off();
    }
    private void On() { Settings.Shared.Changed += look; Downloads.Shared.Changed += look; Updates.Shared.Changed += look; Transcriber.Shared.Changed += look; History.Shared.Changed += look; Dictation.Shared.Changed += look; Timers.Shared.Changed += look; }
    private void Off() { Settings.Shared.Changed -= look; Downloads.Shared.Changed -= look; Updates.Shared.Changed -= look; Transcriber.Shared.Changed -= look; History.Shared.Changed -= look; Dictation.Shared.Changed -= look; Timers.Shared.Changed -= look; }
    private void Look() { if (key != null) { var k = key(); if (isMade && Equals(k, last)) return; last = k; } else if (isMade) return; Redo(); }
    public void Redo() { isMade = true; Content = make(); }
}

/// A button without a look of its own.
sealed class Tap : Button {
    public Tap(UIElement content, Action act, string name = "") { SetResourceReference(StyleProperty, typeof(Button)); Content = content; Click += (_, _) => act(); Cursor = Cursors.Hand; if (name != "") AutomationProperties.SetName(this, name); }
    public Action<bool>? Hover; public Action<bool>? Down;
    protected override void OnMouseEnter(MouseEventArgs e) { base.OnMouseEnter(e); Hover?.Invoke(true); }
    protected override void OnMouseLeave(MouseEventArgs e) { base.OnMouseLeave(e); Hover?.Invoke(false); }
    protected override void OnIsPressedChanged(DependencyPropertyChangedEventArgs e) { base.OnIsPressedChanged(e); Down?.Invoke(IsPressed); }
}

/// Scrolls smoothly, instead of in jumps.
sealed class Scroller : ScrollViewer {
    private double to; private bool isMoving;
    public Scroller() { VerticalScrollBarVisibility = ScrollBarVisibility.Auto; HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled; Focusable = false; Unloaded += (_, _) => Rest(); }
    protected override void OnPreviewMouseWheel(MouseWheelEventArgs e) {
        // A text box or list inside with more to show goes first.
        for (var o = e.OriginalSource as DependencyObject; o != null && o != this; o = o is Visual ? VisualTreeHelper.GetParent(o) : LogicalTreeHelper.GetParent(o)) if (o is ScrollViewer s && s.ScrollableHeight > 0 && (e.Delta < 0 ? s.VerticalOffset < s.ScrollableHeight - 0.5 : s.VerticalOffset > 0.5)) return;
        if (ScrollableHeight <= 0) return;
        e.Handled = true; To((isMoving ? to : VerticalOffset) - e.Delta * 0.8);
    }
    public void To(double y) {
        to = Math.Clamp(y, 0, ScrollableHeight);
        if (Theme.IsCalm) { ScrollToVerticalOffset(to); return; }
        if (!isMoving) { isMoving = true; CompositionTarget.Rendering += Step; }
    }
    private void Rest() { if (isMoving) { isMoving = false; CompositionTarget.Rendering -= Step; } }
    private void Step(object? s, EventArgs e) { double left = to - VerticalOffset; if (Math.Abs(left) < 0.6) { ScrollToVerticalOffset(to); Rest(); } else ScrollToVerticalOffset(VerticalOffset + left * 0.22); }
}

/// Small pieces that everything else is made of.
static class Kit {
    public static readonly FontWeight Semi = FontWeights.SemiBold, Heavy = FontWeights.Bold, Medium = FontWeights.Medium;

    public static TextBlock T(string text, double size = 14, Brush? color = null, FontWeight? weight = null, bool wraps = true, TextAlignment align = TextAlignment.Left, double line = 0) {
        // Segoe has nothing between normal and semibold.
        var t = new TextBlock { Text = text, FontSize = size, FontFamily = Theme.Plain, Foreground = color ?? Theme.Ink, FontWeight = weight == Medium ? Semi : weight ?? FontWeights.Normal, TextWrapping = wraps ? TextWrapping.Wrap : TextWrapping.NoWrap, TextTrimming = wraps ? TextTrimming.None : TextTrimming.CharacterEllipsis, TextAlignment = align };
        if (line > 0) t.LineHeight = line;
        return t;
    }
    /// The same letters as the website.
    public static TextBlock B(string text, double size, FontWeight? weight = null, Brush? color = null, TextAlignment align = TextAlignment.Left) => new() { Text = text, FontSize = size, FontFamily = Theme.Brand, FontWeight = weight ?? Heavy, Foreground = color ?? Theme.Ink, TextWrapping = TextWrapping.Wrap, TextAlignment = align, LineHeight = size * 1.12, LineStackingStrategy = LineStackingStrategy.BlockLineHeight };
    /// A picture from Windows' own set.
    public static TextBlock I(string glyph, double size = 16, Brush? color = null) => new() { Text = glyph, FontSize = size, FontFamily = Theme.Icons, Foreground = color ?? Theme.Ink, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };

    private static void Fill(Panel p, UIElement?[] all) { foreach (var c in all) if (c != null) p.Children.Add(c); }
    public static Stack V(double gap, params UIElement?[] all) { var s = new Stack { Gap = gap }; Fill(s, all); return s; }
    public static Stack H(double gap, params UIElement?[] all) { var s = new Stack { Gap = gap, IsRow = true }; Fill(s, all); return s; }
    public static Grid Z(params UIElement?[] all) { var g = new Grid(); Fill(g, all); return g; }
    /// Something that takes what's left, and something at the end that doesn't.
    public static Grid Ends(UIElement start, UIElement? end, double gap = 20) {
        var g = new Grid { ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto } } }; g.Children.Add(start);
        if (end != null) { Grid.SetColumn(end, 1); if (end is FrameworkElement f) { f.Margin = new(gap, 0, 0, 0); f.VerticalAlignment = VerticalAlignment.Center; } g.Children.Add(end); }
        if (start is FrameworkElement s) s.VerticalAlignment = VerticalAlignment.Center;
        return g;
    }
    /// Something at the start with its own width, then what's left.
    public static Grid Starts(UIElement start, UIElement rest, double gap = 14) {
        var g = new Grid { ColumnDefinitions = { new() { Width = GridLength.Auto }, new() { Width = new(1, GridUnitType.Star) } } }; g.Children.Add(start); Grid.SetColumn(rest, 1); if (rest is FrameworkElement f) { f.Margin = new(gap, 0, 0, 0); f.VerticalAlignment = VerticalAlignment.Center; } g.Children.Add(rest);
        if (start is FrameworkElement s) s.VerticalAlignment = VerticalAlignment.Center;
        return g;
    }
    public static Border Box(UIElement? child, Brush? fill = null, double round = 0, Thickness? pad = null, Brush? line = null, double thick = 1) => new() { Child = child, Background = fill, CornerRadius = new(round), Padding = pad ?? new(0), BorderBrush = line, BorderThickness = new(line == null ? 0 : thick) };
    public static T At<T>(this T e, double left = 0, double top = 0, double right = 0, double bottom = 0) where T : FrameworkElement { e.Margin = new(left, top, right, bottom); return e; }
    public static T Sized<T>(this T e, double wide = double.NaN, double tall = double.NaN) where T : FrameworkElement { e.Width = wide; e.Height = tall; return e; }
    public static T Put<T>(this T e, HorizontalAlignment h = HorizontalAlignment.Stretch, VerticalAlignment v = VerticalAlignment.Stretch) where T : FrameworkElement { e.HorizontalAlignment = h; e.VerticalAlignment = v; return e; }
    public static T Named<T>(this T e, string name) where T : DependencyObject { AutomationProperties.SetName(e, name); return e; }
    public static readonly HorizontalAlignment Left = HorizontalAlignment.Left, Center = HorizontalAlignment.Center, Right = HorizontalAlignment.Right;
    public static readonly VerticalAlignment Top = VerticalAlignment.Top, Mid = VerticalAlignment.Center, Bottom = VerticalAlignment.Bottom;
    public static T Shadow<T>(this T e, double blur = 22, double down = 8, double strength = 0.1) where T : UIElement { e.Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = blur, ShadowDepth = down, Direction = 270, Opacity = strength, Color = Colors.Black, RenderingBias = System.Windows.Media.Effects.RenderingBias.Performance }; return e; }

    // MARK: Moving

    public static readonly IEasingFunction Smooth = new CubicEase { EasingMode = EasingMode.EaseOut }, Both = new CubicEase { EasingMode = EasingMode.EaseInOut }, Springy = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.28 };
    public static void To(this IAnimatable e, DependencyProperty what, double value, double seconds = 0.2, IEasingFunction? ease = null, double after = 0) {
        if (Theme.IsCalm) seconds = after = 0;
        // Something that was never given a size starts from the one it has.
        if (e is FrameworkElement f && double.IsNaN((double)f.GetValue(what))) f.SetValue(what, what == FrameworkElement.WidthProperty ? f.ActualWidth : f.ActualHeight);
        e.BeginAnimation(what, new DoubleAnimation(value, TimeSpan.FromSeconds(seconds)) { EasingFunction = ease ?? Smooth, BeginTime = TimeSpan.FromSeconds(after) });
    }
    /// Slides in from a little way off.
    public static T Enters<T>(this T e, double x = 0, double y = 0, double seconds = 0.4, double after = 0) where T : UIElement {
        var move = new TranslateTransform(x, y); e.RenderTransform = move; e.Opacity = 0;
        e.To(UIElement.OpacityProperty, 1, seconds, after: after); move.To(TranslateTransform.XProperty, 0, seconds, after: after); move.To(TranslateTransform.YProperty, 0, seconds, after: after);
        return e;
    }

    // MARK: Buttons

    public static Tap Big(string text, Action act, bool isDefault = false, bool isOn = true) {
        var back = Box(null, Theme.Ink, 20); var label = B(text, 15.5, Semi, Theme.Paper).Put(Center, Mid); label.Margin = new(24, 0, 24, 0); label.TextWrapping = TextWrapping.NoWrap;
        var all = Z(back, label).Sized(tall: 40); var t = new Tap(all, act, text) { IsDefault = isDefault, IsEnabled = isOn }; Pressable(t, all); t.Hover = h => back.To(UIElement.OpacityProperty, h ? 0.82 : 1, 0.15);
        return t;
    }
    public static Tap Quiet(string text, Action act, bool small = true, string icon = "", bool isOn = true, Brush? color = null) {
        var over = Box(null, Theme.MarkHover, 19); over.Opacity = 0;
        var label = T(text, small ? 13 : 14, color, Medium, false).Put(Center, Mid);
        UIElement inner = icon == "" ? label : H(7, I(icon, small ? 11.5 : 13, color), label); ((FrameworkElement)inner).Margin = new(small ? 13 : 18, 0, small ? 13 : 18, 1); ((FrameworkElement)inner).HorizontalAlignment = Center;
        var all = Z(Box(null, Theme.MarkFill, 19), over, inner).Sized(tall: small ? 28 : 38); var t = new Tap(all, act, text) { IsEnabled = isOn }; Pressable(t, all); t.Hover = h => over.To(UIElement.OpacityProperty, h ? 1 : 0, 0.15);
        return t;
    }
    /// Only words that can be clicked.
    public static Tap Words(string text, Action act, Brush? color = null, double size = 14) { var l = T(text, size, color ?? Theme.Faint, null, false); var t = new Tap(Box(l, Brushes.Transparent, 0, new(2, 4, 2, 4)), act, text); t.Hover = h => l.To(UIElement.OpacityProperty, h ? 0.7 : 1, 0.12); return t; }
    /// Only a picture that can be clicked.
    public static Tap Small(string glyph, string name, Action act, double size = 14, Brush? color = null) { var i = I(glyph, size, color ?? Theme.Faint); var back = Box(i, Brushes.Transparent, 8).Sized(28, 28); var t = new Tap(back, act, name) { ToolTip = name }; t.Hover = h => back.Background = h ? Theme.MarkFill : Brushes.Transparent; return t; }
    private static void Pressable(Tap t, FrameworkElement e) { var s = new ScaleTransform(1, 1); e.RenderTransform = s; e.RenderTransformOrigin = new(0.5, 0.5); t.Down = d => { s.To(ScaleTransform.ScaleXProperty, d ? 0.97 : 1, 0.12); s.To(ScaleTransform.ScaleYProperty, d ? 0.97 : 1, 0.12); }; }

    /// A little switch.
    public static ToggleButton Toggle(string name, bool on, Action<bool> set, bool isOn = true) {
        var fill = Box(null, Theme.Accent, 11); fill.Opacity = on ? 1 : 0; var move = new TranslateTransform(on ? 18 : 0, 0);
        var knob = Box(null, Brushes.White, 9).Sized(18, 18).Put(Left, Mid).At(2).Shadow(4, 1, 0.25); knob.RenderTransform = move;
        var b = new ToggleButton { Content = Z(Box(null, Theme.Fade(Theme.Edge, 0.55), 11), fill, knob).Sized(40, 22), IsChecked = on, Cursor = Cursors.Hand, IsEnabled = isOn }.Named(name);
        void Show(bool v) { fill.To(UIElement.OpacityProperty, v ? 1 : 0, 0.18); move.To(TranslateTransform.XProperty, v ? 18 : 0, 0.22); }
        b.Checked += (_, _) => { Show(true); set(true); }; b.Unchecked += (_, _) => { Show(false); set(false); };
        return b;
    }

    public static readonly DependencyProperty TitleProperty = DependencyProperty.RegisterAttached("Title", typeof(string), typeof(Kit), new(""));
    /// So the search can find it and light it up.
    public static T Findable<T>(this T e, string title) where T : DependencyObject { e.SetValue(TitleProperty, title); return e; }

    public static Border Row(string title, string about = "", UIElement? control = null) => Box(Ends(About(title, about), control), Brushes.Transparent, 14, new(16, 10, 16, 11)).Tall(48).Findable(title);
    private static Border Tall(this Border b, double least) { b.MinHeight = least; return b; }
    private static UIElement About(string title, string about) => about == "" ? T(title) : V(1, T(title), T(about, 12.5, Theme.Faint));

    /// The whole row works, not just the little switch.
    public static Border Switch(string title, bool on, Action<bool> set, string about = "", bool isOn = true) {
        var toggle = Toggle(title, on, set, isOn); var row = Row(title, about, toggle);
        row.Opacity = isOn ? 1 : 0.5;
        if (!isOn) return row;
        row.Cursor = Cursors.Hand; var tint = Theme.Fade(Theme.Ink, 0.035);
        row.MouseEnter += (_, _) => row.Background = tint; row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
        row.MouseLeftButtonUp += (_, e) => { if (!toggle.IsMouseOver) { toggle.IsChecked = toggle.IsChecked != true; e.Handled = true; } };
        return row;
    }

    /// A titled group of rows.
    public static UIElement Card(string title, params UIElement?[] rows) {
        var all = new Stack();
        foreach (var r in rows) { if (r == null) continue; if (all.Children.Count > 0) all.Children.Add(new Border { Height = 1, Background = Theme.Line, Margin = new(16, 0, 16, 0) }); all.Children.Add(r); }
        var box = Box(all, Theme.Card, 15);
        return title == "" ? box : V(9, B(title, 16, Semi).At(2).Findable(title), box);
    }

    /// A row of choices with a pill that slides to the one you pick.
    public static FrameworkElement Segments<TOne>(string title, TOne value, (TOne Value, string Name)[] options, Action<TOne> set, bool fills = true, string[]? icons = null) {
        var pill = Box(null, Theme.Raised, 17).Put(Left).Shadow(5, 1.5, 0.16); var move = new TranslateTransform(); pill.RenderTransform = move;
        var row = new Grid(); List<(Tap Tap, TextBlock Label, TextBlock? Icon)> all = []; int at = Array.FindIndex(options, o => Equals(o.Value, value)); bool isPlaced = false;
        void Place(bool moves) {
            if (at < 0 || at >= all.Count || all[at].Tap.ActualWidth <= 0) { pill.Opacity = at < 0 ? 0 : pill.Opacity; return; }
            var x = all[at].Tap.TranslatePoint(new(), row).X; double wide = all[at].Tap.ActualWidth; pill.Opacity = 1;
            move.To(TranslateTransform.XProperty, x, moves ? 0.32 : 0, Springy); pill.To(FrameworkElement.WidthProperty, wide, moves ? 0.28 : 0);
            for (int i = 0; i < all.Count; i++) { all[i].Label.Foreground = i == at ? Theme.Ink : Theme.Faint; if (all[i].Icon is { } c) c.Foreground = i == at ? Theme.Ink : Theme.Faint; }
        }
        for (int i = 0; i < options.Length; i++) {
            int me = i; row.ColumnDefinitions.Add(new() { Width = fills ? new(1, GridUnitType.Star) : GridLength.Auto });
            var label = T(options[i].Name, 13.5, Theme.Faint, Medium, false).Put(Center, Mid); var icon = icons != null ? I(icons[i], 13, Theme.Faint) : null;
            var inside = icon == null ? (FrameworkElement)label : H(7, icon, label).Put(Center, Mid); inside.Margin = new(options.Length > 3 ? 6 : 13, 0, options.Length > 3 ? 6 : 13, 1);
            var t = new Tap(Box(inside, Brushes.Transparent, 17).Sized(tall: fills ? 34 : 28), () => { if (at == me) return; at = me; Place(true); set(options[me].Value); }, $"{title}: {options[i].Name}");
            t.Hover = h => { if (at != me) label.Foreground = h ? Theme.Ink : Theme.Faint; };
            Grid.SetColumn(t, i); row.Children.Add(t); all.Add((t, label, icon));
        }
        var both = Z(pill, row); both.SizeChanged += (_, _) => { Place(false); isPlaced = true; }; both.Loaded += (_, _) => Place(isPlaced && false);
        return Box(both, Theme.Track, 20, new(3)).Put(fills ? HorizontalAlignment.Stretch : Right);
    }

    /// A setting with a few choices, all in view.
    public static UIElement Pick<TOne>(string title, string about, TOne value, (TOne, string)[] options, Action<TOne> set) {
        if (options.Sum(o => o.Item2.Length) + options.Length * 3 <= 27) return Row(title, about, Segments(title, value, options, set, false));
        return Box(V(10, About(title, about), Segments(title, value, options, set)), null, 0, new(16, 12, 16, 12)).Findable(title);
    }
    /// The same for long names, which get a line each.
    public static UIElement Lines<TOne>(string title, TOne value, (TOne Value, string Name)[] options, Action<TOne> set) {
        var all = new Stack { Gap = 2 };
        void Fill(TOne now) {
            all.Children.Clear();
            foreach (var (v, name) in options) {
                bool isOn = Equals(v, now); var back = Box(Ends(T(name, 13.5, isOn ? Theme.Ink : Theme.Faint, Medium, false), isOn ? I("\uE73E", 12) : null), isOn ? Theme.Raised : Brushes.Transparent, 11, new(12, 0, 12, 0)).Sized(tall: 32); if (isOn) back.Shadow(5, 1.5, 0.14);
                all.Children.Add(new Tap(back, () => { Fill(v); set(v); }, $"{title}: {name}"));
            }
        }
        Fill(value);
        return Box(V(8, T(title), Box(all, Theme.Track, 14, new(3))), null, 0, new(16, 12, 16, 12)).Findable(title);
    }

    /// One of a few big options.
    public static UIElement Options(params (string Icon, string Title, string About, Func<bool> IsOn, Action Pick)[] all) {
        var o = new Stack { Gap = 10 };
        void Fill() {
            o.Children.Clear();
            foreach (var (icon, title, about, isOn, pick) in all) {
                bool on = isOn(); var words = V(2, T(title, 14.5, null, Medium), about == "" ? null : T(about, 12.5, Theme.Faint)); var left = icon == "" ? (UIElement)words : Starts(I(icon, 17, on ? Theme.Ink : Theme.Faint).Sized(24), words, 13);
                var box = Box(Ends(left, Check(on), 12), on ? Theme.Paper : Theme.Card, 14, new(15, 12, 15, 12), on ? Theme.Ink : Theme.Card, 1.5);
                var t = new Tap(box, () => { pick(); Fill(); }, title); t.Hover = h => { if (!isOn()) box.BorderBrush = h ? Theme.Line : Theme.Card; };
                o.Children.Add(t);
            }
        }
        Fill();
        return o;
    }
    public static UIElement Check(bool on, double size = 19) => on ? Z(Box(null, Theme.Ink, size / 2), I("\uE73E", size * 0.55, Theme.Paper)).Sized(size, size) : Box(null, null, size / 2, null, Theme.Edge, 1.4).Sized(size, size);

    // MARK: Boxes to type in

    public static TextBox Field(string hint, string text, Action<string> set, Action? enter = null, bool lines = false, double wide = double.NaN) {
        var b = new TextBox { Text = text, Tag = hint, AcceptsReturn = lines && enter == null, TextWrapping = lines ? TextWrapping.Wrap : TextWrapping.NoWrap, Width = wide }.Named(hint);
        b.TextChanged += (_, _) => set(b.Text);
        if (enter != null) b.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; enter(); } };
        return b;
    }
    public static Slider Slide(string name, double value, double from, double to, Action<double> set, Action? done = null, double wide = 170) {
        var s = new Slider { Minimum = from, Maximum = to, Value = value, Width = wide, IsMoveToPointEnabled = true, SmallChange = (to - from) / 40, LargeChange = (to - from) / 10 }.Named(name);
        s.ValueChanged += (_, e) => set(e.NewValue);
        if (done != null) { s.PreviewMouseLeftButtonUp += (_, _) => done(); s.KeyUp += (_, _) => done(); }
        return s;
    }
    public static FrameworkElement Bar(double f, double wide = double.NaN, double tall = 6) {
        var fill = Box(null, Theme.Accent, tall / 2).Put(Left); var back = Box(fill, Theme.Fade(Theme.Ink, 0.12), tall / 2).Sized(wide, tall);
        back.SizeChanged += (_, _) => fill.Width = Math.Max(tall, back.ActualWidth * Math.Clamp(f, 0, 1));
        return back.Named($"{Math.Round(f * 100)}%");
    }
    /// Keys, as they look on a keyboard.
    public static UIElement KeyCaps(IEnumerable<string> keys) => H(5, keys.Select(k => (UIElement)Box(T(k, 13.5, null, Medium, false), Theme.Field, 7, new(9, 3, 9, 4), Theme.Line)).ToArray());
    public static UIElement Link(string text, string to, Brush? color = null, double size = 14) => Words(text, () => Shell.Open(to), color ?? Theme.AccentText, size);
    /// A strip at the top of a page, showing what its settings do.
    public static UIElement Banner(double tall, UIElement content) { var g = Z(content).Sized(tall: tall); var b = Box(g, Theme.Scene, 16); Round(b, 16); return b; }
    /// Nothing inside pokes out of its corners.
    public static void Round(FrameworkElement e, double round) { void Cut() => e.Clip = new RectangleGeometry(new(0, 0, e.ActualWidth, e.ActualHeight), round, round); e.SizeChanged += (_, _) => Cut(); }

    public const string Styles = """
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Border BorderBrush="{DynamicResource Accent}" BorderThickness="2" CornerRadius="10" Margin="-3" SnapsToDevicePixels="True"/></ControlTemplate></Setter.Value></Setter></Style>
  <ControlTemplate x:Key="Bare" TargetType="ButtonBase"><ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Stretch"/><ControlTemplate.Triggers><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger></ControlTemplate.Triggers></ControlTemplate>
  <Style TargetType="Button"><Setter Property="Template" Value="{StaticResource Bare}"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/></Style>
  <Style TargetType="ToggleButton"><Setter Property="Template" Value="{StaticResource Bare}"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/></Style>
  <Style TargetType="TextBox">
    <Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="CaretBrush" Value="{DynamicResource Ink}"/><Setter Property="SelectionBrush" Value="{DynamicResource Accent}"/><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="14"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="MinHeight" Value="34"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
      <Border x:Name="Back" Background="{DynamicResource Paper}" BorderBrush="{DynamicResource Edge}" BorderThickness="1" CornerRadius="9" Padding="9,6"><Grid>
        <TextBlock x:Name="Hint" Text="{TemplateBinding Tag}" Foreground="{DynamicResource Faint}" Margin="3,0,0,0" IsHitTestVisible="False" Visibility="Collapsed" TextTrimming="CharacterEllipsis" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
        <ScrollViewer x:Name="PART_ContentHost" Focusable="False" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/></Grid></Border>
      <ControlTemplate.Triggers><Trigger Property="Text" Value=""><Setter TargetName="Hint" Property="Visibility" Value="Visible"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Back" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Clear" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Filled" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Grid Background="Transparent"><Border Height="4" CornerRadius="2" Background="{DynamicResource Accent}"/></Grid></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="Slider"><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/><Setter Property="Height" Value="24"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider"><Grid Background="Transparent">
    <Border Height="4" CornerRadius="2" Background="{DynamicResource Edge}" Opacity="0.4" VerticalAlignment="Center"/>
    <Track x:Name="PART_Track"><Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge" Style="{StaticResource Filled}"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge" Style="{StaticResource Clear}"/></Track.IncreaseRepeatButton>
      <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Ellipse Width="18" Height="18" Fill="White"><Ellipse.Effect><DropShadowEffect BlurRadius="5" ShadowDepth="1" Direction="270" Opacity="0.35"/></Ellipse.Effect></Ellipse></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="ScrollBar"><Setter Property="Width" Value="12"/><Setter Property="Background" Value="Transparent"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar"><Grid Background="Transparent" Width="12">
    <Track x:Name="PART_Track" IsDirectionReversed="True"><Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Style="{StaticResource Clear}"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Style="{StaticResource Clear}"/></Track.IncreaseRepeatButton>
      <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="Transparent"><Border x:Name="Bar" Background="{DynamicResource Edge}" CornerRadius="3" Width="6" Opacity="0.45" Margin="0,3"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bar" Property="Opacity" Value="0.8"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="ToolTip"><Setter Property="Background" Value="{DynamicResource Ink}"/><Setter Property="Foreground" Value="{DynamicResource Paper}"/><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="12"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToolTip"><Border Background="{TemplateBinding Background}" CornerRadius="6" Padding="8,4,8,5"><ContentPresenter/></Border></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="ContextMenu"><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="13.5"/><Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu"><Border Margin="10" Background="{DynamicResource Paper}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="12" Padding="5"><Border.Effect><DropShadowEffect BlurRadius="14" ShadowDepth="3" Direction="270" Opacity="0.2"/></Border.Effect><ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False" MaxHeight="640"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle"/></ScrollViewer></Border></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="{x:Static MenuItem.SeparatorStyleKey}" TargetType="Separator"><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Separator"><Border Height="1" Background="{DynamicResource Line}" Margin="10,5"/></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="MenuItem"><Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
    <Grid><Border x:Name="Back" Background="Transparent" CornerRadius="8" Padding="10,0,10,0" Height="32"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <ContentPresenter ContentSource="Icon" VerticalAlignment="Center" HorizontalAlignment="Left"/><ContentPresenter Grid.Column="1" ContentSource="Header" VerticalAlignment="Center" RecognizesAccessKey="False"/>
      <TextBlock x:Name="Mark" Grid.Column="2" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="11" Margin="24,0,0,0" VerticalAlignment="Center"/></Grid></Border>
      <Popup x:Name="PART_Popup" Placement="Right" HorizontalOffset="-6" VerticalOffset="-16" IsOpen="{Binding IsSubmenuOpen, RelativeSource={RelativeSource TemplatedParent}}" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade"><Border Margin="10" Background="{DynamicResource Paper}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="12" Padding="5"><Border.Effect><DropShadowEffect BlurRadius="14" ShadowDepth="3" Direction="270" Opacity="0.2"/></Border.Effect><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle"/></Border></Popup></Grid>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="Mark" Property="Text" Value="&#xE73E;"/></Trigger><Trigger Property="HasItems" Value="True"><Setter TargetName="Mark" Property="Text" Value="&#xE76C;"/></Trigger><Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Back" Property="Background" Value="{DynamicResource MarkFill}"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter></Style>
</ResourceDictionary>
""";
}
