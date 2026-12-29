using System.Diagnostics;
using System.Globalization;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
namespace iMutter;

/// Moves to where it should be the way a real spring would.
sealed class Spring(double at = 0) {
    public double Value = at, Speed;
    public bool Step(double to, double time, double lasts, double bounce) {
        double pull = 2 * Math.PI / lasts, rub = 2 * (1 - bounce) * pull; int n = Math.Max(1, (int)Math.Ceiling(time / 0.004)); double d = time / n;
        for (int i = 0; i < n; i++) { Speed += (pull * pull * (to - Value) - rub * Speed) * d; Value += Speed * d; }
        if (Math.Abs(to - Value) < 0.02 && Math.Abs(Speed) < 0.5) { Value = to; Speed = 0; return false; }
        return true;
    }
    public void Jump(double to) { Value = to; Speed = 0; }
}

/// The black shape that grows out of the side of the screen. It meets the edge in two soft curves, so it looks poured from it.
static class EdgeShape {
    public static Geometry Make(Side side, double wide, double tall, double top, Size room, double swell = 0) {
        double w = Math.Max(0, wide + (side == Side.Top ? 0 : swell)), h = Math.Max(0, tall + (side == Side.Top ? swell : 0)), depth = side == Side.Top ? h : w;
        if (depth <= 0.5 || w <= 1 || h <= 1) return Geometry.Empty;
        double f = Math.Min(14, depth * 0.5), r = Math.Min(24, Math.Min(depth * 0.5, (side == Side.Top ? w : h) * 0.5));
        var g = new StreamGeometry();
        using (var c = g.Open()) {
            void Line(double x, double y) => c.LineTo(new(x, y), false, false); void Curve(double cx, double cy, double x, double y) => c.QuadraticBezierTo(new(cx, cy), new(x, y), false, false);
            if (side == Side.Top) {
                double l = room.Width / 2 - w / 2, e = room.Width / 2 + w / 2;
                c.BeginFigure(new(l - f, 0), true, true); Curve(l, 0, l, f); Line(l, h - r); Curve(l, h, l + r, h); Line(e - r, h); Curve(e, h, e, h - r); Line(e, f); Curve(e, 0, e + f, 0);
            } else {
                // Drawn for the right side, and flipped for the left.
                bool flip = side == Side.Left; double X(double v) => flip ? room.Width - v : v; double x = room.Width + 1, t = top, b = t + h;
                c.BeginFigure(new(X(x), t - f), true, true); Curve(X(x), t, X(x - f), t); Line(X(x - w + r), t); Curve(X(x - w), t, X(x - w), t + r); Line(X(x - w), b - r); Curve(X(x - w), b, X(x - w + r), b); Line(X(x - f), b); Curve(X(x), b, X(x), b + f);
            }
        }
        g.Freeze();
        return g;
    }
}

/// The black shape with the sound bars in it, and words under them.
sealed class EdgeCard : FrameworkElement {
    public Side Side = Side.Right; public bool IsOn, IsError, IsOver, IsPressed, ShowsEnd;
    public double Size = 40, Top = 40, Widest = 216;
    /// Everything bigger, for pictures of it.
    public double Big = 1;
    public string Title = "", Words = ""; public string? Button;
    public Func<double> Level = () => 0.1;
    /// What a click on the black, or on its button, does. Nil for pictures of it.
    public Action? Open, Act;
    /// Where the black part is, for clicks.
    public Rect Frame { get; private set; }
    private Rect buttonAt; private bool overButton;

    private readonly DrawingVisual picture = new(); private readonly Spring wide = new(), tall = new(), lean = new(), on = new(), error = new(), high = new();
    private double level, last; private bool isRunning; private static readonly Stopwatch clock = Stopwatch.StartNew();
    private sealed record Word(string Key, string Text) { public double Born; }
    private List<Word> words = []; private string laid = ""; private string shownTitle = ""; private string? shownButton; private double titleBorn, buttonBorn;
    private readonly Dictionary<(string, double, bool), FormattedText> made = [];
    private static readonly Typeface plain = new(Theme.Plain, FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal);
    private static readonly Brush black = Freeze(0x000000), over = Freeze(0x292929), pressed = Freeze(0x3D3D3D), red = Freeze(0xFF7369);
    private static Brush Freeze(int c) { var b = new SolidColorBrush(Theme.Hex(c)); b.Freeze(); return b; }
    /// Words grow with the shape, a little slower so small ones can still be read.
    public static double ZoomOf(double size) => 1 + (size / 40 - 1) * 0.7;
    private double Zoom => ZoomOf(Size); private double Most => 73 * Zoom;

    public EdgeCard() { AddVisualChild(picture); Loaded += (_, _) => Wake(); Unloaded += (_, _) => Rest(); IsVisibleChanged += (_, _) => { if (IsVisible) Wake(); else Rest(); }; }
    protected override int VisualChildrenCount => 1;
    protected override Visual GetVisualChild(int i) => picture;
    protected override Size MeasureOverride(Size room) => new(double.IsInfinity(room.Width) ? 0 : room.Width, double.IsInfinity(room.Height) ? 0 : room.Height);
    protected override void OnRenderSizeChanged(SizeChangedInfo i) { base.OnRenderSizeChanged(i); Wake(); if (!isRunning) Draw(0); }

    /// Something about it changed.
    public void Wake() { if (isRunning || !IsLoaded || !IsVisible) return; isRunning = true; last = clock.Elapsed.TotalSeconds; CompositionTarget.Rendering += Frame1; }
    public void Rest() { if (!isRunning) return; isRunning = false; CompositionTarget.Rendering -= Frame1; }
    private void Frame1(object? s, EventArgs e) { double now = clock.Elapsed.TotalSeconds, d = Math.Clamp(now - last, 0, 0.05); if (d < 0.004) return; last = now; if (!Draw(d) && !IsOn) Rest(); }
    /// Straight to how it ends up, for pictures of it.
    public void Finish() { last = clock.Elapsed.TotalSeconds; for (int i = 0; i < 80; i++) Draw(0.05); foreach (var w in words) w.Born = -9; titleBorn = buttonBorn = -9; Draw(0); }

    private FormattedText Make(string text, double size, bool isFaint = false) {
        if (made.TryGetValue((text, size, isFaint), out var t)) return t;
        if (made.Count > 400) made.Clear();
        t = new(text, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, plain, size, isFaint ? new SolidColorBrush(Color.FromArgb(158, 255, 255, 255)) : Brushes.White, VisualTreeHelper.GetDpi(this).PixelsPerDip * Big) { MaxLineCount = 1 };
        return made[(text, size, isFaint)] = t;
    }

    private void Take(double now) {
        var key = $"{ShowsEnd}|{Words}";
        if (key != laid) {
            laid = key;
            var all = Phrase.Words(Words);
            // Only the last bit fits, so there's no need to lay out an hour of talking.
            int from = ShowsEnd ? Math.Max(0, (all.Count / 50 - 1) * 50) : 0, to = ShowsEnd ? all.Count : Math.Min(all.Count, 26); var old = words.ToDictionary(w => w.Key, w => w.Born);
            words = Enumerable.Range(from, to - from).Select(i => { var t = all[i] + (!ShowsEnd && i == 25 && all.Count > 26 ? "…" : ""); var k = $"{i} {t}"; return new Word(k, t) { Born = old.TryGetValue(k, out var b) ? b : now + 0.06 }; }).ToList();
        }
        if (Title != shownTitle) { shownTitle = Title; titleBorn = now; }
        if (Button != shownButton) { shownButton = Button; buttonBorn = now; }
    }

    private static double Fade(double now, double born) => Theme.IsCalm ? 1 : Math.Clamp((now - born) / 0.24, 0, 1) is var t ? t * t * (3 - 2 * t) : 1;

    /// False once nothing moves any more.
    private bool Draw(double d) {
        double now = clock.Elapsed.TotalSeconds, z = Zoom; Take(now);
        var room = new Size(ActualWidth / Big, ActualHeight / Big); if (room.Width < 2 || room.Height < 2) return false;
        // Where every word goes, and how much room they need.
        double body = 13.5 * z, x = 0, y = 0, most = Widest * z, widest = 0, line = 0; List<Point> places = [];
        foreach (var w in words) { var t = Make(w.Text, body); double wide1 = Math.Min(t.WidthIncludingTrailingWhitespace, most); if (x > 0 && x + wide1 > most) { x = 0; y += line + 3 * z; } places.Add(new(x, y)); x += wide1 + 4 * z; widest = Math.Max(widest, x - 4 * z); line = t.Height; }
        double wordsTall = words.Count == 0 ? 0 : y + line, wordsShown = Math.Min(wordsTall, Most), titleTall = 0, buttonTall = 0;
        FormattedText? title = Title == "" ? null : Make(Title, 11.5 * z, true), button = Button == null ? null : Make(Button, 12.5 * z);
        if (title != null) { title.MaxTextWidth = most; title.Trimming = TextTrimming.CharacterEllipsis; titleTall = title.Height + (words.Count > 0 || button != null ? 5 : 0); widest = Math.Max(widest, title.Width); }
        if (button != null) { buttonTall = 28 * z + (words.Count > 0 || title != null ? 9 : 0); widest = Math.Max(widest, button.Width + 26 * z); }
        bool hasText = title != null || words.Count > 0 || button != null; double text = titleTall + wordsShown + buttonTall;

        bool calm = Theme.IsCalm; double bare = Size * 0.62 + 20, thin = Size * 0.72 + 38, leanTo = !IsOn || !IsOver || calm ? 0 : IsPressed ? 3 : 11;
        double wideTo = !IsOn ? (Side == Side.Top ? thin : 0) : Math.Max(Side == Side.Top ? thin + 26 : thin, hasText ? widest + 34 * z : 0), notch = Side == Side.Top ? Top : 0, tallTo = !IsOn && Side == Side.Top ? 0 : notch + bare + (hasText && IsOn ? text + 14 * z : 0);
        bool moves = false;
        if (calm) { wide.Jump(wideTo); tall.Jump(tallTo); lean.Jump(0); on.Jump(IsOn ? 1 : 0); error.Jump(IsError ? 1 : 0); high.Jump(text); } else {
            // Growing out is a little livelier than going back in.
            double lasts = !IsOn ? 0.42 : on.Value < 0.9 ? 0.5 : 0.42, bounce = !IsOn ? 0 : on.Value < 0.9 ? 0.24 : 0.12;
            moves |= wide.Step(wideTo, d, lasts, bounce) | tall.Step(tallTo, d, lasts, bounce) | lean.Step(leanTo, d, 0.34, 0.3) | on.Step(IsOn ? 1 : 0, d, 0.36, 0) | error.Step(IsError ? 1 : 0, d, 0.3, 0.2) | high.Step(text, d, 0.42, 0.1);
        }
        double loud = IsOn && !IsError ? Level() : 0; level += (loud - level) * Math.Min(d * (loud > level ? 16 : 7), 1);
        double start = Side == Side.Top ? 0 : Top, w0 = Math.Max(0, wide.Value) + lean.Value, h0 = Math.Max(0, tall.Value) + lean.Value * 0.6, middle = Side == Side.Top ? room.Width / 2 : Side == Side.Right ? room.Width - w0 / 2 : w0 / 2;
        Frame = new((middle - w0 / 2) * Big, start * Big, w0 * Big, h0 * Big);

        using var c = picture.RenderOpen();
        if (Big != 1) c.PushTransform(new ScaleTransform(Big, Big));
        var shape = EdgeShape.Make(Side, w0, h0, start, room, calm || !IsOn ? 0 : level * Size * 0.12);
        if (!shape.IsEmpty()) {
            c.DrawGeometry(IsOver && IsOn ? IsPressed ? pressed : over : black, null, shape);
            c.PushClip(shape);
            // The bars that move with the voice. When nobody's talking they're just dots.
            double show = Math.Clamp(on.Value, 0, 1), dot = Size * 0.1, cy = start + notch + bare / 2 + lean.Value * 0.2, grow = (0.2 + 0.8 * show) * (1 + lean.Value * 0.016), wrong = Math.Clamp(error.Value, 0, 1);
            c.PushTransform(new ScaleTransform(grow, grow, middle, cy)); c.PushOpacity(show);
            if (wrong < 1) {
                c.PushOpacity(1 - wrong); double step = dot * 1.95, x0 = middle - step * 1.5, at = calm ? 0 : now;
                for (int i = 0; i < 4; i++) { double wave = 0.62 + 0.38 * Math.Sin(at * (7.3 + i * 1.7) + i * 1.9), high1 = dot + Size * 0.52 * new[] { 0.62, 1, 0.84, 0.5 }[i] * wave * Math.Min(level * 1.25, 1); c.DrawRoundedRectangle(Brushes.White, null, new(x0 + i * step - dot / 2, cy - high1 / 2, dot, high1), dot / 2, dot / 2); }
                c.Pop();
            }
            if (wrong > 0) { c.PushOpacity(wrong); double k = Size * 0.011 * (0.4 + 0.6 * wrong); c.DrawRoundedRectangle(red, null, new(middle - 2.6 * k, cy - 17 * k, 5.2 * k, 21 * k), 2.6 * k, 2.6 * k); c.DrawEllipse(red, null, new(middle, cy + 12 * k), 3.3 * k, 3.3 * k); c.Pop(); }
            c.Pop(); c.Pop();
            if (hasText && show > 0.01) {
                c.PushOpacity(show); double left = middle - widest / 2, top = start + notch + bare - 1 + lean.Value * 0.3; at0 = top;
                if (title != null) { c.PushOpacity(Fade(now, titleBorn)); c.DrawText(title, new(left, top)); c.Pop(); }
                top += titleTall;
                if (words.Count > 0) {
                    double hidden = ShowsEnd ? Math.Max(0, wordsTall - Most) : 0; c.PushClip(new RectangleGeometry(new(left - 4, top, widest + 8, wordsShown + 1)));
                    for (int i = 0; i < words.Count; i++) { double py = top + places[i].Y - hidden; if (py > top + wordsShown || py < top - line) continue; double f = Fade(now, words[i].Born); if (f <= 0) { moves = true; continue; } if (f < 1) moves = true; c.PushOpacity(f); c.DrawText(Make(words[i].Text, body), new(left + places[i].X, py + 4 * (1 - f))); c.Pop(); }
                    c.Pop(); top += wordsShown;
                }
                if (button != null) {
                    top += words.Count > 0 || title != null ? 9 : 0; var r = new Rect(left, top, button.Width + 26 * z, 28 * z); buttonAt = new(r.X * Big, r.Y * Big, r.Width * Big, r.Height * Big);
                    double f = Fade(now, buttonBorn); if (f < 1) moves = true; c.PushOpacity(f); c.DrawRoundedRectangle(new SolidColorBrush(Color.FromArgb((byte)(overButton ? 78 : 46), 255, 255, 255)), null, r, r.Height / 2, r.Height / 2); c.DrawText(button, new(r.X + 13 * z, r.Y + (r.Height - button.Height) / 2)); c.Pop();
                } else buttonAt = default;
                c.Pop();
            }
            c.Pop();
        }
        if (Big != 1) c.Pop();
        return moves;
    }
    private double at0;

    // MARK: The mouse

    protected override HitTestResult? HitTestCore(PointHitTestParameters p) => Open != null && IsOn && Frame.Contains(p.HitPoint) ? new PointHitTestResult(this, p.HitPoint) : null;
    protected override void OnMouseMove(MouseEventArgs e) { overButton = buttonAt.Contains(e.GetPosition(this)); IsOver = Frame.Contains(e.GetPosition(this)); Cursor = Cursors.Hand; Wake(); }
    protected override void OnMouseLeave(MouseEventArgs e) { overButton = IsOver = IsPressed = false; Wake(); }
    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e) { IsPressed = true; e.Handled = true; Wake(); }
    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e) { if (!IsPressed) return; IsPressed = false; e.Handled = true; Wake(); if (Button != null && buttonAt.Contains(e.GetPosition(this))) Act?.Invoke(); else if (Frame.Contains(e.GetPosition(this))) Open?.Invoke(); }
}
