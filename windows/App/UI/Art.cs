using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
namespace iMutter;

/// The icons, drawn instead of loaded, so they're sharp at every size.
static class Art {
    private static StreamGeometry Shape(double scale) {
        // Drawn on 1024, with the top as zero.
        double right = 1024, left = 176, top = 252, bottom = 772, flare = 92, round = 210, k = 0.36; Point At(double x, double y) => new(x * scale, y * scale);
        var g = new StreamGeometry();
        using (var c = g.Open()) {
            c.BeginFigure(At(right, top - flare), true, true);
            c.BezierTo(At(right, top - flare * k), At(right - flare * k, top), At(right - flare, top), false, false); c.LineTo(At(left + round, top), false, false);
            c.BezierTo(At(left + round * k, top), At(left, top + round * k), At(left, top + round), false, false); c.LineTo(At(left, bottom - round), false, false);
            c.BezierTo(At(left, bottom - round * k), At(left + round * k, bottom), At(left + round, bottom), false, false); c.LineTo(At(right - flare, bottom), false, false);
            c.BezierTo(At(right - flare * k, bottom), At(right, bottom + flare * k), At(right, bottom + flare), false, false);
        }
        g.Freeze();
        return g;
    }
    /// The app's icon: the black shape sliding out of the right side, with sound bars in it.
    public static void Logo(DrawingContext c, double size) {
        double s = size / 1024, r = 228 * s; c.PushClip(new RectangleGeometry(new(0, 0, size, size), r, r));
        c.DrawRectangle(Brushes.White, null, new(0, 0, size, size)); c.DrawGeometry(Brushes.Black, null, Shape(s));
        double[] bars = [128, 304, 220, 100];
        for (int i = 0; i < 4; i++) { double x = 600 + (i - 1.5) * 112, wide = size < 40 ? 66 : 54; c.DrawRoundedRectangle(Brushes.White, null, new((x - wide / 2) * s, (512 - bars[i] / 2) * s, wide * s, bars[i] * s), wide / 2 * s, wide / 2 * s); }
        c.Pop();
        // A white square on a white page needs an edge.
        c.DrawRoundedRectangle(null, new Pen(new SolidColorBrush(Color.FromArgb(34, 0, 0, 0)), Math.Max(1, 6 * s)), new(0.5, 0.5, size - 1, size - 1), r, r);
    }
    public static BitmapSource Picture(int size, Action<DrawingContext, double> draw) {
        var v = new DrawingVisual(); using (var c = v.RenderOpen()) draw(c, size);
        var b = new RenderTargetBitmap(size, size, 96, 96, PixelFormats.Pbgra32); b.Render(v); b.Freeze(); return b;
    }
    private static BitmapSource? icon;
    public static BitmapSource Icon => icon ??= Picture(256, Logo);
    public static byte[] Png(BitmapSource b) { var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(b)); using var m = new MemoryStream(); e.Save(m); return m.ToArray(); }
    /// All sizes in one .ico, for the program file. `iMutter.exe --icon here.ico`
    public static void Save(string to) {
        int[] sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]; var all = sizes.Select(s => Png(Picture(s, Logo))).ToList();
        using var f = new BinaryWriter(File.Create(to)); f.Write((short)0); f.Write((short)1); f.Write((short)sizes.Length); int at = 6 + 16 * sizes.Length;
        for (int i = 0; i < sizes.Length; i++) { f.Write((byte)(sizes[i] % 256)); f.Write((byte)(sizes[i] % 256)); f.Write((short)0); f.Write((short)1); f.Write((short)32); f.Write(all[i].Length); f.Write(at); at += all[i].Length; }
        foreach (var p in all) f.Write(p);
    }

    /// The black shape with its four bars cut out, for the taskbar. Each bar is as tall as its number, from 0 to 1.
    public static void Small(DrawingContext c, double size, Brush color, double[]? bars = null) {
        c.PushTransform(new ScaleTransform(size / 18, size / 18)); bars ??= [0.12, 0.52, 0.8, 0.5];
        var shape = Geometry.Parse("M18,0 C18,2 17,2.5 15,2.5 L6.5,2.5 A6.5,6.5 0 0 0 6.5,15.5 L15,15.5 C17,15.5 18,16 18,18 Z"); var cut = new GeometryGroup();
        for (int i = 0; i < 4; i++) { double tall = 1.5 + 7 * Math.Clamp(bars[i], 0, 1); cut.Children.Add(new RectangleGeometry(new(4 + i * 3, 9 - tall / 2, 1.5, tall), 0.75, 0.75)); }
        c.DrawGeometry(color, null, new CombinedGeometry(GeometryCombineMode.Exclude, shape, cut)); c.Pop();
    }
    /// The same as part of a page.
    public sealed class SmallIcon : FrameworkElement { public SmallIcon(double size) { Width = Height = size; } protected override void OnRender(DrawingContext c) => Small(c, Width, Theme.Deep); }
}
