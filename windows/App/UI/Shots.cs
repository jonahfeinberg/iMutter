using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
namespace iMutter;

/// Pictures of every page, to look at without a PC.
static class Shots {
    private static readonly string to = Paths.Make(Environment.GetEnvironmentVariable("IMUTTER_SHOTS") ?? "shots");
    private static void Save(FrameworkElement e, string name) {
        double k = 1.25, wide = e.ActualWidth + e.Margin.Left * 2, tall = e.ActualHeight + e.Margin.Top * 2; var b = new RenderTargetBitmap((int)(wide * k), (int)(tall * k), 96 * k, 96 * k, PixelFormats.Pbgra32); var under = new DrawingVisual(); using (var d = under.RenderOpen()) { d.DrawRectangle(Theme.Paper, null, new(0, 0, wide, tall)); d.DrawRectangle(new VisualBrush(e) { Stretch = Stretch.None, AlignmentX = AlignmentX.Left, AlignmentY = AlignmentY.Top, ViewboxUnits = BrushMappingMode.Absolute, Viewbox = new(-e.Margin.Left, -e.Margin.Top, wide, tall) }, null, new(0, 0, wide, tall)); } b.Render(under); File.WriteAllBytes(Path.Combine(to, name + ".png"), Art.Png(b));
    }
    public static async Task<(int Pages, List<string> Lost)> Take() {
        AppWindow.IsHidden = true; Art.Save(Path.Combine(to, "icon.ico")); int n = 0; List<string> lost = [];
        var c = Settings.Shared; c.Change(s => { s.Phrases = [new() { Heard = "zeez", Meant = "Aziz" }]; });
        foreach (var look in new[] { Look.Light, Look.Dark }) {
            Theme.Pretend = look; Theme.Moves = look == Look.Light; Theme.Update(); var tag = look == Look.Dark ? "dark" : "light";
            var view = SettingsWindow.View(); var w = new AppWindow("iMutter settings", 920, 720, view); w.Show();
            foreach (var (page, _) in SettingsWindow.All) {
                view.Go(page); await Task.Delay(look == Look.Dark ? 700 : 1900); Save((FrameworkElement)w.Content, $"{tag}-{++n:00}-{page.Replace(" & ", "-").Replace(' ', '-')}");
                if (look == Look.Light) foreach (var i in Finder.All.Where(i => i.Page == page && !view.Has(i.Title))) lost.Add(page + ": " + i.Title);
                if (view.Whole is { } whole && whole.ActualHeight > 660) Save(whole, $"tall-{tag}-{n:00}-{page.Replace(" & ", "-").Replace(' ', '-')}");
            }
            w.Close();
            var setup = new SetupView(null, false); var s = new AppWindow("Set up iMutter", 960, 640, setup, false); s.Show();
            foreach (var step in Enum.GetValues<SetupWindow.Step>()) { setup.Show(step); await Task.Delay(look == Look.Dark ? 900 : 3300); Save((FrameworkElement)s.Content, $"{tag}-setup-{(int)step:00}-{step}"); n++; }
            s.Close(); setup.End();
            var wrong = WrongWindow.Make(new() { Raw = "ask zeez to bring the blue folder", Text = "Ask Zeez to bring the blue folder." }, "Ask Aziz to bring the blue folder."); wrong.Show(); await Task.Delay(400); Save((FrameworkElement)wrong.Content, tag + "-wrong"); wrong.Close();
        }
        Theme.Pretend = null; Theme.Moves = null; Theme.Update();
        // The black shape itself, in all its ways.
        var sheet = new System.Windows.Controls.WrapPanel { Width = 1200, Background = Brushes.LightGray }; List<EdgeCard> cards = [];
        foreach (var side in Enum.GetValues<Side>()) foreach (var (title, words, button, wrong) in new (string, string, string?, bool)[] { ("", "", null, false), ("", "See you Thursday. Bring the blue folder, and ask about the trip while you're there!", null, false), ("Pasta timer", "8 minutes", null, false), ("", "The microphone didn’t start.", "Open settings", true) }) { var e = new EdgeCard { Side = side, Title = title, Words = words, Button = button, IsError = wrong, IsOn = true, ShowsEnd = button == null, Top = side == Side.Top ? 0 : 40, Level = () => 0.6, Width = 290, Height = 270, Margin = new(5) }; cards.Add(e); sheet.Children.Add(new System.Windows.Controls.Border { Background = Brushes.White, Child = e, Margin = new(2) }); }
        var f = new AppWindow("shapes", 1230, 860, sheet); f.Show(); await Task.Delay(300); foreach (var e in cards) e.Finish(); await Task.Delay(700); Save(sheet, "shapes"); f.Close();
        File.WriteAllBytes(Path.Combine(to, "icon.png"), Art.Png(Art.Icon)); File.WriteAllBytes(Path.Combine(to, "tray.png"), Art.Png(Art.Picture(64, (d, s) => { d.DrawRectangle(Brushes.White, null, new(0, 0, s, s)); Art.Small(d, s, Brushes.Black); })));
        AppWindow.IsHidden = false; return (n, lost);
    }
}
