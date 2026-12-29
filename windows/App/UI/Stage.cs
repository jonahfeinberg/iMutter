using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using static iMutter.Kit;
namespace iMutter;

/// Something said out loud, and what gets typed. `Mark` is the part of the result that was fixed.
sealed record Example(string Said, string Got, string Mark = "");

/// Example lines, shared by the setup guide and Settings.
static class Scenes {
    public static readonly Example[] Hello = [new("um, let’s meet Tuesday, wait, I meant Thursday", "Let’s meet Thursday."), new("that was so good, fire emoji", "That was so good 🔥"), new("can you, like, call me at seven thirty PM", "Can you call me at 7:30 PM?")];
    public static readonly Example[] Models = [new("the red one, no, blue", "The blue one."), new("x squared plus three", "x² + 3")];
    public static readonly Example[] Privacy = [new("is anyone else hearing this", "Just your PC."), new("so where does it all go", "Nowhere.")];
    public static readonly Example[] Done = [new("okay, um, I think I’m, like, ready", "I’m ready!")];
    public static readonly Example[] Live = [new("Let’s meet Tuesday, wait, I meant Thursday", "Let’s meet Thursday.", "Thursday"), new("Bring chips, no, actually, salsa", "Bring salsa.", "salsa")];
    public static readonly Example[] Plain = [.. Live.Select(e => new Example(e.Said, e.Said + "."))];
    public static Example[] Ums(Fillers f) { var said = "Um, so I was, like, thinking we should, uh, go"; return [new(said, f == Fillers.Remove ? "So I was thinking we should go." : f == Fillers.Few ? "So I was, like, thinking we should go." : said + ".", f == Fillers.Few ? "like," : "")]; }
    public static Example[] Editing(bool on) { string a = "Bring the red folder. Change red to blue", b = "See you at six. Scratch that. See you at seven"; return on ? [new(a, "Bring the blue folder.", "blue"), new(b, "See you at seven.", "seven")] : [new(a, a + "."), new(b, b + ".")]; }
}

/// A picture that plays over and over while it's on the screen.
abstract class Scene : Grid {
    private CancellationTokenSource? stop;
    protected Scene(string about) { ClipToBounds = true; this.Named(about); Loaded += (_, _) => { stop?.Cancel(); stop = new(); Begin(stop.Token); }; Unloaded += (_, _) => stop?.Cancel(); }
    private async void Begin(CancellationToken t) { try { if (Theme.IsCalm) { Still(); return; } while (!t.IsCancellationRequested) await Play(t); } catch (OperationCanceledException) { } catch (Exception e) { Main.Report(e); } }
    protected abstract Task Play(CancellationToken t);
    /// For people who turned animations off.
    protected virtual void Still() { }
    protected static Task Wait(double s, CancellationToken t) => Task.Delay(TimeSpan.FromSeconds(s), t);
    protected static double Talk() => 0.42 + 0.3 * Math.Sin(Overlay.Now * 5.1) * Math.Sin(Overlay.Now * 2.3);
    /// Puts something by its middle, as a part of the whole.
    protected static void Mid(FrameworkElement e, double x, double y) { e.HorizontalAlignment = Kit.Left; e.VerticalAlignment = Kit.Top; e.Margin = new(); /* Where it was before would count as part of its size. */ e.Measure(new(double.IsNaN(e.Width) ? double.PositiveInfinity : e.Width, double.PositiveInfinity)); double w = double.IsNaN(e.Width) ? e.DesiredSize.Width - e.Margin.Left - e.Margin.Right : e.Width, h = double.IsNaN(e.Height) ? e.DesiredSize.Height - e.Margin.Top - e.Margin.Bottom : e.Height; e.Margin = new(x - w / 2, y - h / 2, -2000, -2000); }
}

/// Typed words with a blinking cursor behind them.
sealed class Typed : TextBlock {
    private readonly Run before = new(), marked = new() { Foreground = Theme.Accent }, after = new(), caret = new("\u2060\u202F\u2060|") { Foreground = Theme.Accent, FontWeight = FontWeights.Light };
    public Typed(double size, FontWeight weight) {
        FontFamily = Theme.Brand; FontSize = size; FontWeight = weight; Foreground = Theme.Deep; TextWrapping = TextWrapping.Wrap; LineHeight = size * 1.12; LineStackingStrategy = LineStackingStrategy.BlockLineHeight; Inlines.AddRange(new Inline[] { before, marked, after, caret });
        var t = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(0.53) }; bool on = true; t.Tick += (_, _) => { on = !on; caret.Foreground = on ? Theme.Accent : Brushes.Transparent; };
        Loaded += (_, _) => { if (!Theme.IsCalm) t.Start(); }; Unloaded += (_, _) => t.Stop();
    }
    public void Show(string text, string mark = "") { int at = mark == "" ? -1 : text.IndexOf(mark, StringComparison.Ordinal); (before.Text, marked.Text, after.Text) = at < 0 ? (text, "", "") : (text[..at], mark, text[(at + mark.Length)..]); }
}

/// The app doing its thing: the black shape slides out of the side with what's being said, then the clean words land on the page.
sealed class QuoteShow : Scene {
    private readonly Example[] examples; private readonly Typed page; private readonly EdgeCard edge;
    public QuoteShow(Example[] examples, double type = 56) : base(examples.Select(e => $"You say: {e.Said}. It types: {e.Got}").Joined(". ")) {
        this.examples = examples; page = new(type, Heavy); edge = new() { ShowsEnd = true, Level = () => Talk() + 0.12 * Math.Sin(Overlay.Now * 9.7) }; Children.Add(page); Children.Add(edge); SizeChanged += (_, _) => Place();
    }
    private void Place() {
        double w = ActualWidth, h = ActualHeight; bool isWide = w > h * 1.9; double big = isWide ? Math.Min(1.5, h / 210) : 1.35;
        edge.Big = big; edge.Top = isWide ? h / big * 0.22 : 60; edge.Widest = isWide ? 190 : 200;
        page.Width = Math.Max(10, isWide ? w * 0.5 : w - 64); Mid(page, isWide ? w * 0.34 : w / 2, h * (isWide ? 0.52 : 0.6));
    }
    private void Say(string s) { edge.Words = s; edge.Wake(); } private void Type(string s) { page.Show(s); Place(); }
    protected override void Still() { edge.IsOn = true; Say(examples[0].Said); Type(examples[0].Got); }
    protected override async Task Play(CancellationToken t) {
        edge.IsOn = false; Say(""); Type(""); await Wait(0.7, t);
        while (true) foreach (var e in examples) {
            edge.IsOn = true; edge.Wake(); await Wait(0.55, t); var said = "";
            foreach (var word in e.Said.Split(' ')) { said += (said == "" ? "" : " ") + word; Say(said); await Wait(word.EndsWith(',') ? 0.36 : 0.19, t); }
            await Wait(0.6, t); var got = "";
            foreach (var word in e.Got.Split(' ')) { got += (got == "" ? "" : " ") + word; Type(got); await Wait(0.045, t); }
            await Wait(0.35, t); edge.IsOn = false; edge.Wake(); await Wait(2.5, t); Say(""); Type(""); await Wait(0.5, t);
        }
    }
}

/// Words lighting up as they're said, with the page filling in to match.
sealed class SpokenShow : Scene {
    private readonly Example[] examples; private readonly bool follows; private readonly TextBlock quote; private readonly Typed result;
    public SpokenShow(Example[] examples, bool follows, double quoteSize, double typeSize, bool onPaper) : base(examples.Select(e => $"You say: {e.Said}. It types: {e.Got}").Joined(". ")) {
        (this.examples, this.follows) = (examples, follows); quote = B("", quoteSize * 1.04, Medium, Theme.Deep); quote.LineHeight = quoteSize * 1.3; result = new(typeSize * 1.04, Semi);
        var page = onPaper ? (FrameworkElement)Paper(result, 112) : new Border { Child = result, MinHeight = 60 }; var all = V(quoteSize * 0.95, quote, page); all.VerticalAlignment = Kit.Mid; Children.Add(all); ClipToBounds = false; // Its paper has a shadow.
    }
    private readonly List<Run> runs = [];
    private void Set(Example e, int landed) { quote.Inlines.Clear(); runs.Clear(); var words = e.Said.Split(' '); quote.Inlines.Add(new Run("“")); for (int i = 0; i < words.Length; i++) { var r = new Run((i == 0 ? "" : " ") + words[i] + (i == words.Length - 1 ? "”" : "")) { Foreground = i < landed ? Theme.Deep : dim }; runs.Add(r); quote.Inlines.Add(r); } }
    private readonly Brush dim = Theme.Fade(Theme.Deep, 0.38);
    protected override void Still() { Set(examples[0], 99); result.Show(examples[0].Got, examples[0].Mark); }
    protected override async Task Play(CancellationToken t) {
        foreach (var e in examples) {
            Set(e, 0); result.Show(""); quote.To(OpacityProperty, 1, 0.25); result.To(OpacityProperty, 1, 0.1); await Wait(0.35, t); var words = e.Said.Split(' ');
            for (int i = 0; i < words.Length; i++) { runs[i].Foreground = Theme.Deep; if (follows) result.Show(words.Take(i + 1).Joined(" ")); await Wait(0.27, t); }
            await Wait(0.55, t); result.Show(e.Got, e.Mark); await Wait(2.7, t); quote.To(OpacityProperty, 0, 0.3); result.To(OpacityProperty, 0, 0.3); await Wait(0.32, t);
        }
    }
    /// A tile of paper, like a note or an email.
    public static Border Paper(UIElement inside, double least = 0) { var b = Box(inside, Theme.Leaf, 18, new(20)).Shadow(26, 10, 0.1); if (least > 0) b.MinHeight = least + 40; return b; }
}

/// A key like the ones on a keyboard.
sealed class Keycap : Grid {
    private readonly Border top, down; private readonly FrameworkElement label, dark; private readonly TranslateTransform move = new();
    public Keycap(string name) {
        double wide = name == "Space" ? 170 : 62; FrameworkElement Label(Brush b) => (name == "Windows" ? Flag(b) : (FrameworkElement)T(name, 17, b, Medium, false)).Put(Kit.Center, Kit.Mid); label = Label(Theme.Deep); dark = Label(Theme.Leaf);
        label.Margin = dark.Margin = new(14, 0, 14, 1); top = Box(null, Theme.Leaf, 13).Shadow(9, 4, 0.15); down = Box(null, Theme.Deep, 13); down.Opacity = dark.Opacity = 0; MinWidth = wide; Height = 56; RenderTransform = move;
        foreach (var e in new UIElement[] { top, down, label, dark }) Children.Add(e); this.Named(name);
    }
    /// Four squares, like on the real key. Not every PC has them as a letter.
    public static FrameworkElement Flag(Brush b, double size = 1) { var g = new GeometryGroup(); foreach (var (x, y) in new[] { (0, 0), (10, 0), (0, 10), (10, 10) }) g.Children.Add(new RectangleGeometry(new(x, y, 8.8, 8.8), 1, 1)); return new System.Windows.Shapes.Path { Data = g, Fill = b, Width = 19 * size, Height = 19 * size, Stretch = Stretch.Uniform }; }
    public void Press(bool on) { down.To(OpacityProperty, on ? 1 : 0, 0.09); dark.To(OpacityProperty, on ? 1 : 0, 0.09); move.To(TranslateTransform.YProperty, on ? 3 : 0, 0.18, Springy); }
    public static Stack Row(IEnumerable<string> names, double gap = 10) => H(gap, names.Select(n => (UIElement)new Keycap(n)).ToArray());
}

/// The talk keys, being pressed the ways that work.
sealed class KeyStage : Scene {
    private readonly Stack keys; private readonly TextBlock how = T("", 15, Theme.Deep, Medium).Put(Kit.Center);
    public KeyStage(Shortcut s) : base($"Hold {s.Words} to talk, or tap twice to go hands-free. Escape cancels.") { keys = Keycap.Row(s.Labels).Put(Kit.Center); Children.Add(V(20, keys, how).Put(Kit.Center, Kit.Mid)); }
    private void Press(bool on) { foreach (Keycap k in keys.Children) k.Press(on); }
    protected override void Still() => how.Text = "Hold to talk, or tap twice to go hands-free";
    protected override async Task Play(CancellationToken t) {
        try {
            how.Text = "Hold to talk, let go to finish"; how.Enters(0, 0, 0.25); await Wait(0.5, t); Press(true); await Wait(2.2, t); Press(false); await Wait(0.7, t);
            how.Text = "Tap twice to go hands-free"; how.Enters(0, 0, 0.25); await Wait(0.5, t); for (int i = 0; i < 2; i++) { Press(true); await Wait(0.18, t); Press(false); await Wait(0.24, t); } await Wait(2, t);
        } finally { Press(false); }
    }
}

/// The black shape hearing something and answering it.
sealed class AssistantStage : Scene {
    private static readonly (string Said, string Title, string Got)[] turns = [("What’s 18% of 42?", "18% of 42", "7.56"), ("What was that plus 5?", "7.56 + 5", "12.56"), ("Set a pasta timer for 8 minutes", "Pasta timer", "8 minutes"), ("Remind me to call Mom at 5", "Call Mom", "Today at 5:00 PM"), ("Next song", "", "Next song")];
    private readonly bool isOn, isShort; private readonly TextBlock got, title; private readonly Stack text; private readonly EdgeCard edge; private bool answered;
    public AssistantStage(bool isOn = true, bool isShort = false) : base(isOn ? "Asking “what’s 18% of 42” and getting 7.56" : "Saying “what’s 18% of 42”, and the words being typed") {
        (this.isOn, this.isShort) = (isOn, isShort); got = B("", isShort ? 38 : 46, Heavy, Theme.Deep); title = T("", 15, Theme.Fade(Theme.Deep, 0.7), Medium); text = V(6, got, title); edge = new() { ShowsEnd = true, Widest = 170, Level = () => answered ? 0.05 : Talk() }; Children.Add(text); Children.Add(edge); SizeChanged += (_, _) => Place();
    }
    private void Place() { double w = ActualWidth, h = ActualHeight; edge.Big = isShort ? 1.12 : 1.35; edge.Top = isShort ? 26 : 70; text.Width = Math.Max(10, isShort ? w * 0.5 : w - 64); Mid(text, isShort ? w * 0.32 : w / 2, h * (isShort ? 0.5 : 0.7)); }
    private void Show(string a, string b) { got.Text = a; title.Text = b; title.Visibility = b == "" ? Visibility.Collapsed : Visibility.Visible; Place(); }
    protected override void Still() { edge.IsOn = answered = true; edge.Words = turns[0].Said; Show(isOn ? turns[0].Got : turns[0].Said, isOn ? turns[0].Title : ""); }
    protected override async Task Play(CancellationToken t) {
        edge.IsOn = answered = false; edge.Words = ""; Show("", ""); await Wait(0.6, t);
        while (true) foreach (var turn in turns) {
            edge.Words = ""; answered = false; edge.IsOn = true; edge.Wake(); await Wait(0.5, t); var said = "";
            foreach (var word in turn.Said.Split(' ')) { said += (said == "" ? "" : " ") + word; edge.Words = said; edge.Wake(); if (!isOn) Show(said, ""); await Wait(0.2, t); }
            await Wait(0.45, t); answered = true; if (isOn) { Show(turn.Got, turn.Title); text.Enters(0, 6, 0.3); } else if (!turn.Said.EndsWith('?')) Show(said + ".", "");
            await Wait(0.7, t); edge.IsOn = false; edge.Wake(); await Wait(1.5, t); text.To(OpacityProperty, 0, 0.25); await Wait(0.4, t); Show("", ""); text.To(OpacityProperty, 1, 0);
        }
    }
}

/// Moves a mouse pointer around in the pictures.
sealed class Pointer : Grid {
    private readonly TextBlock arrow, back; private readonly TranslateTransform move = new(); private readonly ScaleTransform scale = new(1, 1);
    public Pointer() { Width = Height = 28; HorizontalAlignment = Kit.Left; VerticalAlignment = Kit.Top; IsHitTestVisible = false; back = I("\uE8B0", 26, Theme.Leaf); arrow = I("\uE8B0", 26, Theme.Deep); back.Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 3, ShadowDepth = 0, Color = Colors.White, Opacity = 1 }; Children.Add(back); Children.Add(arrow); var g = new TransformGroup(); g.Children.Add(scale); g.Children.Add(move); RenderTransform = g; }
    public void Go(double x, double y, double seconds = 0) { move.To(TranslateTransform.XProperty, x, seconds, Both); move.To(TranslateTransform.YProperty, y, seconds, Both); }
    public void Click(bool on) { scale.To(ScaleTransform.ScaleXProperty, on ? 0.8 : 1, 0.1); scale.To(ScaleTransform.ScaleYProperty, on ? 0.8 : 1, 0.1); }
}

static class Pictures {
    public static Border Bone(double wide, double tall, double strength = 0.14, double round = -1) => Box(null, Theme.Fade(Theme.Deep, strength), round < 0 ? tall / 2 : round).Sized(wide, tall).Put(double.IsNaN(wide) ? HorizontalAlignment.Stretch : Kit.Left);
    /// A little window with something in it.
    public static Border Window(UIElement inside, double wide, double tall) { var g = Z(inside); Round(g, 13); return Box(g, Theme.Leaf, 14).Sized(wide, tall).Shadow(28, 9, 0.16); }
    public static void Pop(FrameworkElement e, bool on, double seconds = 0.35) { if (e.RenderTransform is not ScaleTransform s) { s = new(0.92, 0.92); e.RenderTransform = s; e.RenderTransformOrigin = new(0.5, 0.5); } s.To(ScaleTransform.ScaleXProperty, on ? 1 : 0.92, seconds, on ? Springy : Smooth); s.To(ScaleTransform.ScaleYProperty, on ? 1 : 0.92, seconds, on ? Springy : Smooth); e.To(UIElement.OpacityProperty, on ? 1 : 0, seconds * 0.7); }
    public static UIElement Settings(string title) {
        var side = Box(V(9, [.. Enumerable.Range(0, 5).Select(i => (UIElement)Box(null, new SolidColorBrush(Color.FromArgb((byte)(i == 0 ? 255 : 100), 255, 255, 255)), 2.5).Sized(40, 5).Put(Kit.Left))]), Brushes.Black, 0, new(16)).Sized(74);
        return Starts(side.Put(Kit.Left), Box(V(11, B(title, 20, Heavy, Theme.Deep), Bone(double.NaN, 48, 0.08, 8), Bone(double.NaN, 7), Bone(90, 7)), null, 0, new(16)), 0).Stretchy();
    }
    private static Grid Stretchy(this Grid g) { foreach (FrameworkElement e in g.Children) e.VerticalAlignment = VerticalAlignment.Stretch; return g; }
    public static Border Bubble(string text, bool isMine) { var b = Box(T(text, 16, isMine ? Brushes.White : Theme.Deep), isMine ? Theme.Accent : Theme.Leaf, 19, new(15, 9, 15, 11)); b.MaxWidth = 290; return b.Put(isMine ? Kit.Right : Kit.Left); }
}

/// The mouse goes to the black shape, clicks it, and a window opens.
sealed class ClickStage : Scene {
    private readonly EdgeCard edge = new() { Size = 46, Words = "See you Thursday.", ShowsEnd = true, Widest = 170, IsOn = true, Level = Talk }; private readonly Pointer mouse = new(); private Border? window;
    public ClickStage() : base("The mouse clicking the black shape, and iMutter opening") { Children.Add(edge); Children.Add(mouse); SizeChanged += (_, _) => { if (window != null) Children.Remove(window); window = Pictures.Window(Pictures.Settings("General"), ActualWidth * 0.72, 190); window.Opacity = 0; Mid(window, ActualWidth * 0.46, ActualHeight * 0.67); Children.Insert(1, window); edge.Top = ActualHeight * 0.2; Pictures.Pop(window, false, 0); }; }
    protected override void Still() { edge.IsOver = true; mouse.Go(ActualWidth - 58, ActualHeight * 0.2 + 84); }
    protected override async Task Play(CancellationToken t) {
        double w = ActualWidth, h = ActualHeight; edge.IsOver = false; edge.Wake(); Pictures.Pop(window!, false, 0.25); mouse.Go(w * 0.3, h * 0.85, 0.8); await Wait(1.6, t);
        mouse.Go(w - 72, h * 0.2 + 70, 0.8); await Wait(0.6, t); edge.IsOver = true; edge.Wake(); await Wait(1, t);
        mouse.Click(true); edge.IsPressed = true; edge.Wake(); await Wait(0.2, t); mouse.Click(false); edge.IsPressed = false; edge.Wake(); Pictures.Pop(window!, true); await Wait(2.4, t);
    }
}

/// A video gets dragged to the black shape, and turns into words.
sealed class CatchStage : Scene {
    private readonly EdgeCard edge = new() { Size = 46, Words = "Drop it to transcribe", Widest = 170, Level = () => 0.12 }; private readonly Grid file; private readonly TranslateTransform move = new(); private readonly ScaleTransform size = new(1, 1); private Border? window; private readonly List<Border> lines = [];
    public CatchStage() : base("A video being dragged to the black shape and turning into text") {
        var tile = Box(I("\uE768", 22, Theme.Leaf), Theme.Fade(Theme.Deep, 0.82), 11).Sized(84, 58); var p = new Pointer(); p.Go(64, 42); file = Z(tile.Put(Kit.Left, Kit.Top), p).Sized(100, 80).Put(Kit.Left, Kit.Top); file.RenderTransform = new TransformGroup { Children = { size, move } };
        Children.Add(edge); Children.Add(file); SizeChanged += (_, _) => { if (window != null) Children.Remove(window); lines.Clear(); double w = ActualWidth; foreach (var f in new[] { 1, 0.92, 0.97, 0.6 }) { var b = Pictures.Bone(w * 0.58 * f, 7, 0.16); b.RenderTransform = new ScaleTransform(0, 1); lines.Add(b); } window = Pictures.Window(V(11, [B("Transcribe", 20, Heavy, Theme.Deep), .. lines]).At(20, 20, 20, 0), w * 0.72, 150); Mid(window, w * 0.46, ActualHeight * 0.7); Children.Insert(1, window); edge.Top = ActualHeight * 0.2; Pictures.Pop(window, false, 0); };
    }
    private void Go(double x, double y, double s) { move.To(TranslateTransform.XProperty, x - 42, s, Both); move.To(TranslateTransform.YProperty, y - 29, s, Both); }
    private void Lines(bool on) { int i = 0; foreach (var l in lines) ((ScaleTransform)l.RenderTransform).To(ScaleTransform.ScaleXProperty, on ? 1 : 0, on ? 0.5 : 0, after: on ? 0.1 * i++ : 0); }
    protected override void Still() { edge.IsOn = edge.IsOver = true; Go(ActualWidth - 96, ActualHeight * 0.2 + 122, 0); }
    protected override async Task Play(CancellationToken t) {
        double w = ActualWidth, h = ActualHeight; edge.IsOn = edge.IsOver = false; edge.Wake(); Pictures.Pop(window!, false, 0.25); Lines(false); Go(w * 0.3, h * 0.62, 0); size.To(ScaleTransform.ScaleXProperty, 1, 0); size.To(ScaleTransform.ScaleYProperty, 1, 0); file.To(OpacityProperty, 1, 0.3); await Wait(1, t);
        Go(w - 96, h * 0.2 + 122, 0.9); await Wait(0.45, t); edge.IsOn = edge.IsOver = true; edge.Wake(); await Wait(1.5, t);
        size.To(ScaleTransform.ScaleXProperty, 0.5, 0.25); size.To(ScaleTransform.ScaleYProperty, 0.5, 0.25); file.To(OpacityProperty, 0, 0.25); await Wait(0.35, t); edge.IsOn = edge.IsOver = false; edge.Wake(); Pictures.Pop(window!, true, 0.4); Lines(true); await Wait(2.7, t);
    }
}

/// The corner by the clock, for the two pictures below.
static class Corner {
    public static Border Bar(UIElement? icon) { var b = Box(null, Theme.Leaf, 14).Sized(double.NaN, 48); var row = H(15, I("\uE70E", 11, Theme.Deep), icon, I("\uE701", 15, Theme.Deep), I("\uE767", 15, Theme.Deep), V(0, T("9:41 AM", 12, Theme.Deep, null, false, TextAlignment.Right), T("12/29/2026", 12, Theme.Deep, null, false, TextAlignment.Right))).Put(Kit.Right, Kit.Mid).At(0, 0, 18, 0); var start = H(16, Keycap.Flag(Theme.Accent, 0.8), I("\uE721", 15, Theme.Deep), I("\uE8B7", 16, Theme.Deep)).Put(Kit.Left, Kit.Mid).At(20); b.Child = Z(start, row); return b.Shadow(22, 5, 0.09); }
}

/// A PC starting up, and iMutter showing up by the clock, or not.
sealed class LoginStage : Scene {
    private readonly bool isOn; private readonly Stack starting; private readonly Border bar; private readonly FrameworkElement icon = new Art.SmallIcon(19); private readonly RotateTransform spin = new();
    public LoginStage(bool isOn) : base(isOn ? "A PC starting, with iMutter by its clock" : "A PC starting, without iMutter") {
        this.isOn = isOn; var ring = new Ellipse { Width = 34, Height = 34, StrokeThickness = 4, Stroke = Theme.Deep, StrokeDashArray = [5, 30], StrokeDashCap = PenLineCap.Round, RenderTransform = spin, RenderTransformOrigin = new(0.5, 0.5) };
        starting = V(34, Keycap.Flag(Theme.Deep, 3), ring.Put(Kit.Center)).Put(Kit.Center, Kit.Mid); var slot = new Border { Width = 21, Child = icon }; bar = Corner.Bar(isOn ? slot : null); bar.VerticalAlignment = Kit.Bottom; bar.Margin = new(28, 0, 28, 100); bar.RenderTransform = new TranslateTransform(); Children.Add(starting); Children.Add(bar); Pictures.Pop(icon, false, 0); bar.Opacity = 0;
        Loaded += (_, _) => { if (!Theme.IsCalm) spin.BeginAnimation(RotateTransform.AngleProperty, new DoubleAnimation(0, 360, TimeSpan.FromSeconds(1.1)) { RepeatBehavior = RepeatBehavior.Forever }); }; Unloaded += (_, _) => spin.BeginAnimation(RotateTransform.AngleProperty, null);
    }
    protected override void Still() { starting.Opacity = 0; bar.Opacity = 1; Pictures.Pop(icon, true, 0); }
    protected override async Task Play(CancellationToken t) {
        Pictures.Pop(icon, false, 0.1); bar.To(OpacityProperty, 0, 0.2); starting.To(OpacityProperty, 1, 0.2); await Wait(1.9, t);
        starting.To(OpacityProperty, 0, 0.3); bar.To(OpacityProperty, 1, 0.5); var m = (TranslateTransform)bar.RenderTransform; m.To(TranslateTransform.YProperty, 14, 0); m.To(TranslateTransform.YProperty, 0, 0.5); await Wait(0.8, t); Pictures.Pop(icon, true, 0.45); await Wait(3.2, t);
    }
}

/// The icon by the clock being clicked, and then Settings in its menu.
sealed class FindStage : Scene {
    private readonly Border bar, menu, slot, last; private readonly Pointer mouse = new(); private readonly TextBlock lastText, lastIcon;
    public FindStage() : base("iMutter’s icon by the clock being clicked, and then Settings in its menu") {
        slot = Box(new Art.SmallIcon(19).Put(Kit.Center, Kit.Mid), Brushes.Transparent, 8).Sized(34, 32); bar = Corner.Bar(slot); bar.VerticalAlignment = Kit.Bottom; bar.Margin = new(28, 0, 28, 60);
        static Border Item(string title, string icon, out TextBlock a, out TextBlock b) { a = I(icon, 15, Theme.Deep).Sized(20); b = T(title, 14.5, Theme.Deep, null, false); return Box(H(10, a, b), Brushes.Transparent, 8, new(10, 0, 10, 0)).Sized(tall: 32); }
        last = Item("Settings…", "\uE713", out lastIcon, out lastText);
        menu = Box(V(3, Item("Microphone", "\uE720", out _, out _), Item("Writing style", "\uE70F", out _, out _), Item("Recent", "\uE823", out _, out _), new Border { Height = 1, Background = Theme.Fade(Theme.Deep, 0.1), Margin = new(10, 4, 10, 4) }, last, Item("Quit iMutter", "\uE7E8", out _, out _)), Theme.Leaf, 14, new(7)).Sized(226).Put(Kit.Right, Kit.Bottom).At(0, 0, 70, 120).Shadow(26, 8, 0.13);
        Children.Add(bar); Children.Add(menu); Children.Add(mouse); Pictures.Pop(menu, false, 0);
    }
    private void On(bool on) { last.Background = on ? Theme.Deep : Brushes.Transparent; lastText.Foreground = lastIcon.Foreground = on ? Theme.Leaf : Theme.Deep; }
    private Point At(FrameworkElement e) => e.TranslatePoint(new(e.ActualWidth * 0.55, e.ActualHeight * 0.6), this);
    protected override void Still() { Pictures.Pop(menu, true, 0); On(true); mouse.Opacity = 0; }
    protected override async Task Play(CancellationToken t) {
        On(false); slot.Background = Brushes.Transparent; Pictures.Pop(menu, false, 0.15); mouse.Go(ActualWidth * 0.25, ActualHeight * 0.4, 0.8); await Wait(1.7, t);
        var a = At(slot); mouse.Go(a.X, a.Y, 0.8); await Wait(1, t); mouse.Click(true); await Wait(0.12, t); mouse.Click(false); slot.Background = Theme.Fade(Theme.Deep, 0.12); Pictures.Pop(menu, true, 0.2); await Wait(0.7, t);
        var b = At(last); mouse.Go(b.X, b.Y, 0.7); await Wait(0.6, t); On(true); await Wait(0.5, t); mouse.Click(true); await Wait(0.15, t); mouse.Click(false); await Wait(1.4, t);
    }
}

/// A message that goes out when it's told to.
sealed class SendStage : Scene {
    private readonly bool isOn; private readonly Border mine = Pictures.Bubble("be there in five", true); private readonly TextBlock box;
    public SendStage(bool isOn, string order) : base(isOn ? $"Saying “be there in five, {order}”, and the message going out" : $"Saying “{order}”, and the words being typed") {
        this.isOn = isOn; box = T(isOn ? "Message" : "be there in five " + order, 16, isOn ? Theme.Fade(Theme.Deep, 0.55) : Theme.Deep); var quote = B("", 19, Medium, Theme.Deep, TextAlignment.Center); quote.Inlines.Clear(); quote.Inlines.Add(new Run("“Be there in five, ")); quote.Inlines.Add(new Run(order) { Foreground = Theme.Accent, FontWeight = Heavy }); quote.Inlines.Add(new Run("”"));
        Children.Add(V(12, Pictures.Bubble("you coming?", false), mine, quote.At(0, 60, 0, 0), Box(box, Theme.Leaf, 22, new(16, 9, 16, 11))).Put(HorizontalAlignment.Stretch, Kit.Mid).At(38, 38, 38, 38)); Pictures.Pop(mine, false, 0);
    }
    protected override void Still() { if (isOn) Pictures.Pop(mine, true, 0); }
    protected override async Task Play(CancellationToken t) { if (!isOn) { await Wait(60, t); return; } box.Text = "Message"; Pictures.Pop(mine, false, 0.3); await Wait(1.5, t); Pictures.Pop(mine, true, 0.4); box.Text = "Sent"; await Wait(2.6, t); }
}

/// Shows a message the way it would look in each kind of app.
static class StyleStage {
    public const string Asks = "where are you??", Sample = "Yeah, I’m almost there! Don’t start without me. What does Priya want at 8:15 PM?";
    public static UIElement Make(WritingStyle style, string asks = Asks, string sample = Sample) {
        var text = style.Apply(sample, [], true);
        if (style.Name == "Texting") return V(10, Pictures.Bubble(asks, false), Pictures.Bubble(text, true)).Put(HorizontalAlignment.Stretch, Mid).At(30, 30, 30, 30);
        return SpokenShow.Paper(V(11, T(style.Name == "Email" ? "Re: Tonight" : "Untitled", 17, Theme.Deep, Semi), new Border { Height = 1, Background = Theme.Fade(Theme.Deep, 0.12) }, T(text, 15.5, Theme.Deep, line: 23))).Put(HorizontalAlignment.Stretch, Mid).At(30, 30, 30, 30);
    }
}

/// A little screen. Click a side to have the black shape come out of it.
static class DesktopStage {
    public static UIElement Make() {
        var edge = new EdgeCard { Words = "See you Thursday.", ShowsEnd = true, Widest = 84, IsOn = true, Level = () => Overlay.Talk(Overlay.Now), IsHitTestVisible = false }; var g = new Grid();
        var note = Box(V(8, H(5, [.. Enumerable.Range(0, 3).Select(_ => (UIElement)Pictures.Bone(8, 8, 0.16))]), T("Notes for Friday", 14, Theme.Deep, Semi).At(0, 4), T("Bring the blue folder and ask about the trip. The bus leaves at eight, so be there early.", 12.5, Theme.Deep, line: 18)), Theme.Leaf, 12, new(14)).Shadow(20, 6, 0.1); g.Children.Add(note);
        var bar = Box(H(6, [.. Enumerable.Range(0, 4).Select(_ => (UIElement)Pictures.Bone(9, 9, 0.25, 2.5))]).Put(Center, Mid), Theme.Fade(Theme.Leaf, 0.8)).Sized(tall: 20).Put(HorizontalAlignment.Stretch, Bottom); g.Children.Add(bar);
        List<(Side Side, Tap Tap, Ellipse Ring)> spots = [];
        foreach (var s in Enum.GetValues<Side>()) { var ring = new Ellipse { Width = 26, Height = 26, StrokeThickness = 1.5, StrokeDashArray = [2.6, 2.6], Stroke = Theme.Fade(Theme.Deep, 0.4) }; var t = new Tap(Z(new Border { Background = Brushes.Transparent }, ring).Sized(60, 60), () => Settings.Shared.Change(c => c.Side = s), s.ToString()); spots.Add((s, t, ring)); g.Children.Add(t); }
        g.Children.Add(edge);
        void Fill() {
            var c = Settings.Shared.Choices; double w = g.ActualWidth, h = g.ActualHeight; if (w < 10) return;
            if (edge.Side != c.Side) { edge.Side = c.Side; edge.Enters(0, 0, 0.3); }
            edge.Size = 14 + c.BubbleSize * 0.45; edge.Top = c.Side == Side.Top ? 0 : h * 0.24; edge.Wake(); edge.Opacity = 1; note.Width = w * 0.56; note.Height = h * 0.52; note.Put(Left, Top).At(w * 0.22, h * 0.36);
            foreach (var (s, t, ring) in spots) { ring.Opacity = s == c.Side ? 0 : 1; t.Put(Left, Top).At((s == Side.Left ? 28 : s == Side.Right ? w - 28 : w / 2) - 30, (s == Side.Top ? 26 : h * 0.36) - 30); }
        }
        g.SizeChanged += (_, _) => Fill(); Action again = Fill; g.Loaded += (_, _) => { Settings.Shared.Changed += again; Fill(); }; g.Unloaded += (_, _) => Settings.Shared.Changed -= again; Round(g, 10);
        return Box(Box(g, Theme.Scene, 10), Theme.Scene, 14, null, Theme.Leaf, 5).Shadow(26, 9, 0.12);
    }
}

/// The shape of a sound, drawn from the sound itself, with its volume underneath.
static class SoundStage {
    /// Tells the picture that a sound just started.
    public static event Action? Played; public static void Tell() => Played?.Invoke();
    public static UIElement Make(double tall) {
        var bars = new Stack { IsRow = true, Gap = 5, Height = tall + 14, HorizontalAlignment = Center }; var all = Enumerable.Range(0, 30).Select(_ => Box(null, Theme.Accent, 3).Sized(6, 7)).ToList(); foreach (var b in all) bars.Children.Add(b);
        var percent = T("", 13, Theme.Deep, Medium, false, TextAlignment.Right).Sized(40); Slider slide = null!; bool isFilling = false; Border pill = null!;
        void Fill() {
            var c = Settings.Shared.Choices; double loud = c.Volume(c.Sounds); var shape = Chime.Shape(c.Sounds); isFilling = true; if (slide != null) slide.Value = loud; isFilling = false; percent.Text = $"{Math.Round(loud * 100)}%"; bool off = c.Sounds == Sounds.Off;
            for (int i = 0; i < all.Count; i++) { all[i].To(FrameworkElement.HeightProperty, 7 + shape[Math.Min(i, shape.Length - 1)] * tall * (0.35 + 0.65 * loud), 0.4, Springy); all[i].Background = off ? Theme.Fade(Theme.Deep, 0.25) : Theme.Accent; }
            if (pill != null) { pill.Opacity = off ? 0.4 : 1; pill.IsEnabled = !off; }
        }
        slide = Slide("Volume", 0.25, 0, 1, v => { if (!isFilling) Settings.Shared.Change(c => c.Volumes[c.Sounds.ToString()] = v); }, () => { Chime.Play(Chime.Kind.Start); Tell(); }, 185);
        pill = Box(H(12, I("\uE993", 14, Theme.Deep), slide, percent).Put(Center, Mid), Theme.Leaf, 21).Sized(300, 42).Put(Center).Shadow(12, 3, 0.1); Fill();
        void Light() { if (Theme.IsCalm) return; for (int i = 0; i < all.Count; i++) all[i].BeginAnimation(UIElement.OpacityProperty, new DoubleAnimationUsingKeyFrames { BeginTime = TimeSpan.FromSeconds(i / 30.0 * 0.45), KeyFrames = { new LinearDoubleKeyFrame(1, TimeSpan.Zero), new LinearDoubleKeyFrame(0.35, TimeSpan.FromSeconds(0.08)), new LinearDoubleKeyFrame(1, TimeSpan.FromSeconds(0.35)) } }); }
        var v = V(tall * 0.2, bars, pill).Put(HorizontalAlignment.Stretch, Mid); v.Loaded += (_, _) => { Settings.Shared.Changed += Fill; Played += Light; Fill(); }; v.Unloaded += (_, _) => { Settings.Shared.Changed -= Fill; Played -= Light; };
        return v;
    }
}

/// What happens to a song while someone talks.
static class MusicStage {
    public static UIElement Make(bool pauses) {
        static Border Card(string title, string icon, bool pauses) => SpokenShow.Paper(Ends(Starts(I(icon, 24, Theme.Deep).Sized(40), T(title, 16, Theme.Deep, Semi), 14), Box(I(pauses ? "\uE769" : "\uE768", 16, Theme.Leaf), pauses ? Theme.Accent : Theme.Deep, 21).Sized(42, 42).Named(pauses ? "Goes quiet" : "Keeps playing")));
        return V(14, Card("Playing out loud", "\uE7F5", pauses), Card("Headphones in", "\uE7F6", false)).Put(HorizontalAlignment.Stretch, Mid).At(34, 34, 34, 34);
    }
}
