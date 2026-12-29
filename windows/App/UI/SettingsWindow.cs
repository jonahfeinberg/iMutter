using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Shell;
using System.Windows.Threading;
using static iMutter.Kit;
namespace iMutter;

static class SettingsWindow {
    public static readonly (string Name, string Icon)[][] Groups = [
        [("General", "\uE713"), ("Talking", "\uE720"), ("Assistant", "\uE99A"), ("Transcribe", "\uE8D6"), ("Cleanup", "\uEA99"), ("Writing style", "\uE70F")],
        [("Names & words", "\uE82D"), ("Snippets", "\uE8C8"), ("On screen", "\uE7F4"), ("Sounds", "\uE767")],
        [("Models", "\uE950"), ("Privacy", "\uE72E"), ("Plugins", "\uEA86"), ("Stats", "\uE9D2"), ("About", "\uE946")]];
    public static readonly (string Name, string Icon)[] All = [.. Groups.SelectMany(g => g)];
    private static AppWindow? window; private static SettingsView? view; private static string page = "General";
    public static bool IsOpen => window?.IsVisible == true;

    public static void Show(string to = "", bool quietly = false) {
        if (to != "") page = All.FirstOrDefault(p => p.Name.Low() == to.Low()).Name ?? page;
        if (window == null) {
            view = new(); window = new AppWindow("iMutter settings", 920, 720, view) { MinWidth = 800, MinHeight = 660 };
            window.Closed += (_, _) => { window = null; view = null; Overlay.IsPreviewing = SetupWindow.WantsPreview; };
            window.StateChanged += (_, _) => Overlay.IsPreviewing = window?.WindowState != WindowState.Minimized && page == "On screen";
        }
        view!.Go(page); window.Front(quietly);
    }
    public static void Close() => window?.Close();
    /// For checks: the pages without a window.
    public static SettingsView View() => new();
    public static void Remember(string to) => page = to;
}

sealed class SettingsView : Grid {
    private const double wide = 204, tall = 33, gap = 12, start = 92;
    private readonly List<(string Name, Tap Tap, TextBlock Label, TextBlock Icon)> rows = []; private readonly System.Windows.Shapes.Path shape; private readonly TranslateTransform move = new(); private readonly TextBox search; private readonly ContentControl body = new() { Focusable = false }; private Scroller? scroller; private string page = "", light = "";
    private static readonly Brush quiet = Frozen(0.78), hint = Frozen(0.62);
    private static Brush Frozen(double o) { var b = new SolidColorBrush(Colors.White) { Opacity = o }; b.Freeze(); return b; }
    private static double TopOf(string page) { double y = start; foreach (var g in SettingsWindow.Groups) { int i = Array.FindIndex(g, p => p.Name == page); if (i >= 0) return y + i * tall; y += g.Length * tall + gap; } return start; }

    public SettingsView() {
        ColumnDefinitions.Add(new() { Width = new(wide) }); ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
        var side = new Grid { Background = Brushes.Black, ClipToBounds = true };
        // The same shape as the one on the edge of the screen, but it's the page flowing into the black.
        shape = new() { Data = EdgeShape.Make(Side.Right, wide - 10, tall, 20, new(wide, tall + 40)), Fill = Theme.Paper, VerticalAlignment = Top, HorizontalAlignment = Kit.Left, RenderTransform = move, IsHitTestVisible = false }; side.Children.Add(shape);
        var list = new Stack { Gap = gap, Margin = new(10, start, 0, 0), VerticalAlignment = Top };
        foreach (var group in SettingsWindow.Groups) {
            var some = new Stack(); foreach (var (name, icon) in group) {
                var i = I(icon, 14.5, quiet).Sized(20); var l = B(name, 15.5, Medium, quiet); l.VerticalAlignment = Mid; l.TextWrapping = TextWrapping.NoWrap;
                var t = new Tap(Box(H(10, i, l), Brushes.Transparent, 0, new(12, 0, 0, 0)).Sized(tall: tall), () => { search!.Text = ""; Go(name); }, name); t.Hover = h => { if (page != name || IsFinding) l.Foreground = i.Foreground = h ? Brushes.White : quiet; };
                rows.Add((name, t, l, i)); some.Children.Add(t);
            }
            list.Children.Add(some);
        }
        side.Children.Add(list);
        search = new TextBox { Foreground = Brushes.White, CaretBrush = Brushes.White, FontSize = 13, Template = (ControlTemplate)System.Windows.Markup.XamlReader.Parse("""<ControlTemplate TargetType="TextBox" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><Border x:Name="Back" CornerRadius="9" Background="#24FFFFFF"><Grid Margin="10,0,8,0"><TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="#9EFFFFFF" VerticalAlignment="Center"/><TextBlock x:Name="Hint" Text="Search settings" Foreground="#9EFFFFFF" Margin="22,0,0,1" VerticalAlignment="Center" IsHitTestVisible="False" Visibility="Collapsed"/><ScrollViewer x:Name="PART_ContentHost" Focusable="False" Margin="19,0,0,1" VerticalAlignment="Center"/></Grid></Border><ControlTemplate.Triggers><Trigger Property="Text" Value=""><Setter TargetName="Hint" Property="Visibility" Value="Visible"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Back" Property="Background" Value="#38FFFFFF"/></Trigger></ControlTemplate.Triggers></ControlTemplate>"""), Height = 30, MinHeight = 30, VerticalAlignment = Top, Margin = new(12, 48, 12, 0) }.Named("Search settings");
        search.TextChanged += (_, _) => Fill(); search.KeyDown += (_, e) => { if (e.Key == Key.Escape) { search.Text = ""; Keyboard.ClearFocus(); e.Handled = true; } else if (e.Key == Key.Enter && Finder.Find(search.Text).FirstOrDefault() is { } first) { Open(first); e.Handled = true; } };
        side.Children.Add(search);
        side.Children.Add(H(1, T("Made by", 12.5, hint), Link("Jonah Feinberg", "https://jonahfeinberg.com", Brushes.White, 12.5)).Put(Kit.Left, Bottom).At(22, 0, 0, 15));
        Children.Add(side); SetColumn(body, 1); Children.Add(body); body.HorizontalContentAlignment = HorizontalAlignment.Stretch; body.VerticalContentAlignment = VerticalAlignment.Stretch;
        PreviewKeyDown += (_, e) => { if (e.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control) { search.Focus(); search.SelectAll(); e.Handled = true; } };
        Unloaded += (_, _) => { if (page == "On screen") Overlay.IsPreviewing = false; };
    }
    private bool IsFinding => search.Text.Trim() != "";

    public void Go(string to, string setting = "") {
        bool isNew = to != page; page = to; light = setting; SettingsWindow.Remember(to);
        if (search.Text != "") search.Text = ""; else if (isNew || body.Content == null) Fill();
        if (setting != "") Main.Post(Find);
    }
    private void Open(Finder.Item i) { Keyboard.ClearFocus(); Go(i.Page, i.Title); }

    private void Fill() {
        move.To(TranslateTransform.YProperty, TopOf(page) - 20, body.Content == null ? 0 : 0.4, Springy); shape.To(OpacityProperty, IsFinding ? 0 : 1, 0.15);
        foreach (var (name, _, label, icon) in rows) { bool on = name == page && !IsFinding; label.Foreground = icon.Foreground = on ? Theme.Ink : quiet; label.FontWeight = on ? Semi : Medium; }
        var content = V(26, B(IsFinding ? "Search" : page, 34), IsFinding ? Results() : Pages.Make(page));
        content.MaxWidth = 620; content.Margin = new(38, 40, 38, 38);
        scroller = new Scroller { Content = content }; body.Content = scroller; content.Enters(0, 0, 0.18);
        Overlay.IsPreviewing = page == "On screen" && !IsFinding;
    }

    private UIElement Results() {
        var found = Finder.Find(search.Text).Take(12).ToList();
        if (found.Count == 0) return V(4, T("Nothing with that name", 15, null, Medium), T("Try another word, like “sound” or “keys”.", 14, Theme.Faint));
        return Card("", [.. found.Select(i => {
            var icon = SettingsWindow.All.First(p => p.Name == i.Page).Icon; var b = Box(Ends(Starts(I(icon, 15).Sized(22), V(1, T(i.Title), i.Title != i.Page ? T(i.Page, 12.5, Theme.Faint) : null), 13), I("\uE76C", 11, Theme.Faint)), Brushes.Transparent, 14, new(16, 6, 16, 7)); b.MinHeight = 50;
            var t = new Tap(b, () => Open(i), i.Title); t.Hover = h => b.Background = h ? Theme.Fade(Theme.Ink, 0.035) : Brushes.Transparent; return (UIElement)t;
        })]);
    }

    /// Lights up the setting the search led to.
    private void Find() {
        if (light == "" || scroller == null) return;
        scroller.UpdateLayout(); var e = Named(scroller, light); if (e == null) return;
        var y = e.TranslatePoint(new(), (UIElement)scroller.Content).Y + ((FrameworkElement)scroller.Content).Margin.Top; scroller.To(y - (scroller.ViewportHeight - e.ActualHeight) / 2);
        var glow = new SolidColorBrush(Theme.Accent.Color) { Opacity = 0.16 }; if (e is Border b) b.Background = glow; else if (e is TextBlock t) t.Background = glow;
        glow.BeginAnimation(Brush.OpacityProperty, new DoubleAnimation(0, TimeSpan.FromSeconds(0.5)) { BeginTime = TimeSpan.FromSeconds(2.2) }); light = "";
    }
    private static FrameworkElement? Named(DependencyObject o, string title) {
        if (o.GetValue(TitleProperty) as string == title && o is FrameworkElement f) return f;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) if (Named(VisualTreeHelper.GetChild(o, i), title) is { } found) return found;
        return null;
    }
    public FrameworkElement? Whole => scroller?.Content as FrameworkElement;
    /// For checks: whether a setting is really on its page.
    public bool Has(string title) => scroller != null && Named(scroller, title) != null;
}

/// Finds settings by what they're called, or by what people would call them.
static class Finder {
    public sealed record Item(string Page, string Title, string Also = "");
    /// The titles are the same as on the pages, so the right one can light up. Checks look at that.
    public static readonly Item[] All = [
        new("General", "Talk", "keys shortcut hotkey keyboard ctrl control windows hold press hands-free"), new("General", "Literal", "keys shortcut hotkey exact words"),
        new("General", "Appearance", "dark mode light white theme color look"), new("General", "Open when my PC starts", "start startup launch automatically login"), new("General", "Microphone", "input mic headset"),
        new("General", "Setup guide", "tutorial intro replay help tour"), new("General", "Uninstall iMutter", "delete remove app"),
        new("Talking", "Fix “wait, I meant…” as I go", "corrections mistakes change mind"), new("Talking", "Voice edits", "scratch that change replace selected text editing"), new("Talking", "When to type", "live pause wait sure speed timing"),
        new("Talking", "Literal mode", "exact words no cleanup"), new("Talking", "Only listen to me", "other people voices background noise my voice"), new("Talking", "Teach my voice", "sample train recognize speaker"),
        new("Talking", "“Send it” sends it", "enter return message submit"), new("Talking", "“Enter” and “press enter” do too", "return send"),
        new("Assistant", "Assistant", "commands voice orders actions timers reminders search math click"), new("Assistant", "Your commands", "custom own shortcuts phrases automation"), new("Assistant", "Things to say", "help examples what can it do list"),
        new("Transcribe", "Transcribe a file or link", "video audio youtube recording mp3 podcast subtitles transcript"),
        new("Cleanup", "Filler words", "um uh like remove"), new("Cleanup", "Make paragraphs", "line breaks spacing long"), new("Cleanup", "Understand what’s on screen", "context names nearby app website"),
        new("Writing style", "Writing style", "tone texting email formal casual lowercase capitals punctuation"), new("Writing style", "How should it sound?", "tone formal casual neat"), new("Writing style", "Short forms", "abbreviations slang idk bc texting"), new("Writing style", "Learn from my corrections", "fixes adapt style"), new("Writing style", "Everything else", "which style where apps default"),
        new("Names & words", "Always spell these right", "names dictionary vocabulary spelling words add"), new("Names & words", "Phrases to remember", "that was wrong misheard replace instead always"), new("Names & words", "Learn from my fixes", "names corrections remember"),
        new("Snippets", "Say this, get that", "snippets text expansion templates shortcuts"),
        new("On screen", "Show it while I talk", "black shape bubble overlay hide"), new("On screen", "Where", "side position left right top edge shape"), new("On screen", "Size", "bigger smaller shape"), new("On screen", "Changed words shimmer", "glint animation highlight"),
        new("Sounds", "Sounds", "chime start stop volume silent beep"), new("Sounds", "Mute my PC while I talk", "audio sound quiet silence video volume"), new("Sounds", "Pause music too", "spotify apple music song"),
        new("Models", "Listening", "speech model parakeet download"), new("Models", "Understanding", "language model gemma download ai"), new("Models", "Video links", "yt-dlp youtube helper"), new("Models", "Remove all models", "delete uninstall free space disk storage"), new("Models", "Unload when idle", "memory ram free gb slow vram graphics"), new("Models", "Unload on low battery", "power memory"),
        new("Privacy", "Keep history", "recent save words delete"), new("Privacy", "Clear history", "delete recent remove"), new("Privacy", "Turn off in password fields", "secure passwords"), new("Privacy", "Mistake file", "report wrong bug email feedback"), new("Privacy", "Microphone access", "permission allow"),
        new("Plugins", "Plugins folder", "scripts extensions add-ons"),
        new("Stats", "Stats", "words a minute time saved numbers most used reset"),
        new("About", "Updates", "new version check upgrade github"), new("About", "Check by itself", "updates automatic daily launch new version"), new("About", "Contact", "email help support feedback jonah"), new("About", "License", "open source mit github"),
    ];
    private static List<string> Words(string s) => s.Low().Unaccented().Replace("’", "").Replace("'", "").SplitBy(c => !char.IsLetterOrDigit(c)).Where(w => w != "").Select(w => w.ToString()).ToList();
    private static readonly HashSet<string> small = ["the", "a", "my", "i", "to", "how", "do", "setting", "settings", "turn", "on", "off", "is", "where"];

    /// The best ones first. Every word has to fit somewhere, but it doesn't have to be finished or spelled quite right.
    public static List<Item> Find(string typed) {
        var all = Words(typed); var kept = all.Where(w => !small.Contains(w)).ToList(); var want = kept.Count == 0 ? all : kept; if (want.Count == 0) return [];
        static int Fit(string word, List<string> list) => list.Contains(word) ? 3 : list.Any(l => l.StartsWith(word, StringComparison.Ordinal)) ? 2 : word.Length > 4 && list.Any(l => l.Length > 3 && (Phrase.Distance(l, word) <= 1 || word.StartsWith(l, StringComparison.Ordinal))) ? 1 : 0;
        List<(Item, int Sum)> found = [];
        foreach (var item in All) { var (title, also, page) = (Words(item.Title), Words(item.Also), Words(item.Page)); var fits = want.Select(w => Math.Max(Fit(w, title) * 4, Math.Max(Fit(w, also) * 2, Fit(w, page)))).ToList(); if (fits.All(f => f > 0)) found.Add((item, fits.Sum())); }
        return [.. found.OrderByDescending(f => f.Sum).Select(f => f.Item1)];
    }
}
