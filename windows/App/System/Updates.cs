using System.Diagnostics;
using System.Reflection;
using System.Text.Json;
using Microsoft.Win32;
namespace iMutter;

/// Looks on GitHub for a newer version, when iMutter opens, once a day or when asked, and installs it.
sealed class Updates {
    public static readonly Updates Shared = new();
    public sealed record Release(string Version, string Page, string? File, string Sum, long Size);
    public string Message { get; private set; } = ""; public Release? Found { get; private set; } public bool IsBusy { get; private set; }
    /// Updating didn't work, so the page on GitHub is the way.
    public bool Failed { get; private set; }
    public event Action? Changed;
    public const string Installer = "iMutter-Setup.exe", Home = "https://github.com/jonahfeinberg/iMutter";
    public static string Version { get; } = Assembly.GetExecutingAssembly().GetName().Version is { } v ? v.Build > 0 ? $"{v.Major}.{v.Minor}.{v.Build}" : $"{v.Major}.{v.Minor}" : "0.1";
    private static string Feed => Paths.Pretend("IMUTTER_FEED") ?? "https://api.github.com/repos/jonahfeinberg/iMutter/releases?per_page=20";
    private static string Host => Paths.Pretend("IMUTTER_FEED") != null ? "127.0.0.1" : "github.com";
    private void Say(string m) { Message = m; Changed?.Invoke(); }
    public static int Compare(string a, string b) { static int[] P(string s) => s.TrimStart('v').Split('.').Select(x => int.TryParse(x, out var n) ? n : 0).Concat([0, 0, 0, 0]).Take(4).ToArray(); var (x, y) = (P(a), P(b)); for (int i = 0; i < 4; i++) if (x[i] != y[i]) return x[i].CompareTo(y[i]); return 0; }

    /// `quietly` is for setup: when there's nothing new, or no internet, nobody has to know.
    public async void Check(bool quietly = false) { await Look(); if (quietly && Found == null) Say(""); }

    /// When iMutter opens. Says something only if there's a new version.
    public async void CheckAtLaunch() {
        var c = Settings.Shared.Choices;
        if (!c.ChecksDaily || !c.DidSetup) return;
        // The internet may need a moment after the PC starts.
        foreach (var wait in new[] { 2, 20, 60 }) { await Task.Delay(wait * 1000); if (Found != null) return; if (await Look()) break; }
        if (Found is { } f) await Tell(f); else Say("");
    }
    /// From the tray. This one always answers.
    public async void CheckNow() {
        Dictation.Shared.Say("Checking for updates…", lasts: 12);
        await Look();
        if (Found is { } f) await Tell(f); else Dictation.Shared.Say(Message);
    }
    private async Task Tell(Release r) {
        while (Dictation.Shared.IsActive || SetupWindow.IsOpen) await Task.Delay(1000);
        Notes.Told = r.Version;
        Dictation.Shared.Say($"iMutter {r.Version} is out!", button: "Update", lasts: 15, action: Open);
    }

    /// The latest noon that has passed.
    public static DateTime Noon(DateTime now) => now.TimeOfDay >= TimeSpan.FromHours(12) ? now.Date.AddHours(12) : now.Date.AddHours(-12);
    private DateTime retry = DateTime.MinValue;
    /// Called every few seconds. If the PC was asleep at noon, this happens when it wakes up.
    public async void CheckDaily() {
        var c = Settings.Shared.Choices; var now = DateTime.Now;
        if (!c.ChecksDaily || !c.DidSetup || IsBusy || now < retry || Dictation.Shared.IsActive || Dictation.Shared.Note != null) return;
        // Starts with the next noon.
        if (Notes.Checked is not { } last) { Notes.Checked = now; return; }
        if (last >= Noon(now) && last <= now.AddDays(1)) return;
        // Without internet, it tries again in half an hour.
        retry = now.AddMinutes(30);
        if (!await Look()) { Say(""); return; }
        Notes.Checked = now;
        if (Found is not { } f) { Say(""); return; }
        // Once for each version. After that, it's in the menu.
        if (Notes.Told == f.Version) return;
        while (Dictation.Shared.IsActive || Dictation.Shared.Note != null) await Task.Delay(1000);
        await Tell(f);
    }

    /// Updates, with the page that shows how it's going.
    public void Open() { SettingsWindow.Show("about"); Install(); }
    public void OpenPage() { if (Found is { } f) Shell.Open(f.Page); }

    /// False if GitHub didn't answer.
    public async Task<bool> Look() {
        for (int i = 0; i < 20 && IsBusy; i++) await Task.Delay(100);
        if (IsBusy) return false;
        IsBusy = true; Found = null; Failed = false; Say("Checking…");
        try {
            using var soon = new CancellationTokenSource(10_000); using var ask = new HttpRequestMessage(HttpMethod.Get, Feed); ask.Headers.Accept.ParseAdd("application/vnd.github+json");
            using var answer = await Fetch.Web.SendAsync(ask, soon.Token);
            if (!answer.IsSuccessStatusCode) { Say("GitHub isn’t answering. Try again later."); return false; }
            using var all = JsonDocument.Parse(await answer.Content.ReadAsStringAsync(soon.Token));
            // Some versions are only for the Mac.
            foreach (var r in all.RootElement.EnumerateArray()) {
                if (r.GetProperty("draft").GetBoolean() || r.GetProperty("prerelease").GetBoolean()) continue;
                var file = r.GetProperty("assets").EnumerateArray().FirstOrDefault(a => a.GetProperty("name").GetString() == Installer);
                if (file.ValueKind == JsonValueKind.Undefined) continue;
                string version = r.GetProperty("tag_name").GetString()!.TrimStart('v'), page = r.GetProperty("html_url").GetString()!, from = file.GetProperty("browser_download_url").GetString()!; var sum = file.TryGetProperty("digest", out var d) ? d.GetString() ?? "" : "";
                if (Compare(version, Version) <= 0 || (Found != null && Compare(version, Found.Version) <= 0) || new Uri(page).Host != Host) continue;
                bool isGood = new Uri(from).Host == Host && sum.StartsWith("sha256:", StringComparison.Ordinal);
                Found = new(version, page, isGood ? from : null, isGood ? sum[7..] : "", file.GetProperty("size").GetInt64());
            }
            Say(Found == null ? "You have the newest version." : $"Version {Found.Version} is ready.");
            return true;
        } catch { Say("Couldn’t reach GitHub. Check your internet."); return false; } finally { IsBusy = false; Changed?.Invoke(); }
    }

    /// Downloads the new version, checks it, and lets its installer put it in this one's place.
    public async void Install() {
        if (Found is not { } f || IsBusy) return;
        if (Dictation.Shared.IsActive) { Say("Finish talking first, then try again."); return; }
        IsBusy = true; Failed = false;
        try {
            if (f.File == null) throw new Trouble("This one has to be downloaded from GitHub.");
            Say($"Downloading {f.Version}…");
            var to = Path.Combine(Paths.Make(Path.Combine(Paths.Root, "Update")), Installer); Paths.Delete(to);
            await Fetch.Get(f.File, to, f.Size, f.Sum, p => Main.Post(() => Say($"Downloading {f.Version}… {Math.Round(p * 100)}%")), default);
            Say("Installing…");
            // Someone may have started talking during the download.
            while (Dictation.Shared.IsActive) await Task.Delay(300);
            Process.Start(new ProcessStartInfo(to, "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /REOPEN=1") { UseShellExecute = true });
            Main.Quit();
        } catch (Exception e) { Failed = true; Say(e is Trouble ? e.Message : "Windows didn’t let iMutter update itself."); } finally { IsBusy = false; Changed?.Invoke(); }
    }
}

/// Small things to remember that aren't settings.
static class Notes {
    private static string PathOf(string name) => Path.Combine(Paths.Root, name + ".note");
    private static string? Get(string name) { try { return File.Exists(PathOf(name)) ? File.ReadAllText(PathOf(name)) : null; } catch { return null; } }
    public static DateTime? Checked { get => DateTime.TryParse(Get("checked"), out var d) ? d : null; set => Paths.Write(PathOf("checked"), value?.ToString("O") ?? ""); }
    public static string? Told { get => Get("told"); set => Paths.Write(PathOf("told"), value ?? ""); }
}

/// Opens iMutter when Windows starts.
static class LoginItem {
    private const string run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public static bool IsOn { get { try { using var k = Registry.CurrentUser.OpenSubKey(run); return k?.GetValue("iMutter") is string s && s.Contains(Environment.ProcessPath!, StringComparison.OrdinalIgnoreCase); } catch { return false; } } }
    public static void Set(bool on) { if (Paths.IsTesting) return; try { using var k = Registry.CurrentUser.CreateSubKey(run); if (on) k.SetValue("iMutter", $"\"{Environment.ProcessPath}\" --quiet"); else k.DeleteValue("iMutter", false); } catch { } }
}

static class Uninstall {
    public static string Program => Path.Combine(AppContext.BaseDirectory, "unins000.exe");
    public static bool IsPossible => File.Exists(Program);
    /// Windows' own uninstaller asks about the rest.
    public static void Ask() { if (!IsPossible) { Shell.Open("ms-settings:appsfeatures"); return; } Shell.Open(Program); }
}
