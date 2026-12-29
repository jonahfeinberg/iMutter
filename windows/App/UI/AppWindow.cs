using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shell;
using static iMutter.Kit;
namespace iMutter;

/// A clean window, with its three buttons on the page itself.
sealed class AppWindow : Window {
    private readonly Grid all; private readonly TextBlock big; private readonly StackPanel buttons;
    /// For checks: windows stay out of the way.
    public static bool IsHidden;
    public AppWindow(string title, double wide, double tall, UIElement content, bool resizes = true) {
        Title = title; Width = wide; Height = tall; Background = Theme.Paper; FontFamily = Theme.Plain; FontSize = 14; UseLayoutRounding = true; WindowStartupLocation = WindowStartupLocation.CenterScreen;
        ResizeMode = resizes ? ResizeMode.CanResize : ResizeMode.CanMinimize; Icon = Art.Icon;
        // Small screens, or ones with everything scaled up.
        MaxWidth = resizes ? double.PositiveInfinity : wide; var room = SystemParameters.WorkArea; if (tall > room.Height) Height = room.Height; if (wide > room.Width) Width = room.Width;
        WindowChrome.SetWindowChrome(this, new() { CaptionHeight = 36, GlassFrameThickness = new(0, 0, 0, 1), CornerRadius = new(0), ResizeBorderThickness = new(resizes ? 6 : 0), UseAeroCaptionButtons = false });
        big = I("\uE922", 10);
        Tap Button(TextBlock icon, string name, Action act, bool isClose = false) { var b = Box(icon, Brushes.Transparent).Sized(46, 34); var t = new Tap(b, act, name) { Cursor = Cursors.Arrow, IsTabStop = false }; t.Hover = h => { b.Background = !h ? Brushes.Transparent : isClose ? new SolidColorBrush(Theme.Hex(0xC42B1C)) : Theme.Fade(Theme.Ink, 0.08); icon.Foreground = h && isClose ? Brushes.White : Theme.Ink; }; WindowChrome.SetIsHitTestVisibleInChrome(t, true); return t; }
        buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top };
        buttons.Children.Add(Button(I("\uE921", 10), "Minimize", () => WindowState = WindowState.Minimized));
        if (resizes) buttons.Children.Add(Button(big, "Maximize", () => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized));
        buttons.Children.Add(Button(I("\uE8BB", 10), "Close", Close, true));
        Content = all = Z(content, buttons);
        StateChanged += (_, _) => { all.Margin = new(WindowState == WindowState.Maximized ? 7 : 0); big.Text = WindowState == WindowState.Maximized ? "\uE923" : "\uE922"; };
        SourceInitialized += (_, _) => Shade(this);
        if (IsHidden) { ShowInTaskbar = false; ShowActivated = false; WindowStartupLocation = WindowStartupLocation.Manual; Left = -5000; Top = 0; }
    }
    public static void Shade(Window w) {
        var h = new WindowInteropHelper(w).Handle; if (h == 0) return;
        int dark = Theme.IsDark ? 1 : 0, round = 2;
        Native.DwmSetWindowAttribute(h, 20, ref dark, 4);
        if (w is AppWindow) Native.DwmSetWindowAttribute(h, 33, ref round, 4);
    }
    /// Quietly means the app in front keeps the keyboard.
    public async void Front(bool quietly = false) {
        ShowActivated = !quietly && !IsHidden;
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        if (IsHidden) return;
        if (quietly) { Topmost = true; Topmost = false; return; }
        Activate();
        await Ui.Bring(new WindowInteropHelper(this).Handle);
    }
}
