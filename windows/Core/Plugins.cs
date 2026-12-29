using System.Diagnostics;
using System.Text;
using System.Text.Json;
namespace iMutter;

/// Small add-ons. Each is a folder with a `plugin.json` and a script. The script gets the finished text on its
/// standard input and prints the text to use instead. Plugins stay off until the person turns them on.
public sealed record Plugin(string Folder, Plugin.Info About) {
    /// `When`: only run when the text matches this pattern. Runs every time without one.
    public sealed class Info { public string Name { get; set; } = ""; public string? About { get; set; } public string? When { get; set; } public string Run { get; set; } = ""; }
    public string Id => Path.GetFileName(Folder);
    private static readonly JsonSerializerOptions loose = new() { PropertyNameCaseInsensitive = true };

    public static List<Plugin> All() {
        List<Plugin> o = [];
        try {
            foreach (var folder in Directory.GetDirectories(Paths.Plugins)) try {
                var info = JsonSerializer.Deserialize<Info>(File.ReadAllText(Path.Combine(folder, "plugin.json")), loose);
                if (info is { Name: not "", Run: not "" } && info.Run.IndexOfAny(['/', '\\', ':']) < 0) o.Add(new(folder, info));
            } catch { }
        } catch { }
        return o.OrderBy(p => p.About.Name).ToList();
    }

    public static async Task<string> Apply(string text, List<string> on) {
        if (on.Count == 0) return text;
        foreach (var plugin in All().Where(p => on.Contains(p.Id))) try {
            if (plugin.About.When is string when && !Phrase.Matches(when, text)) continue;
            if (await plugin.Run(text) is string made) text = made;
        } catch { }
        return text;
    }

    /// Gives up after three seconds, so a stuck script can't hold up typing.
    private async Task<string?> Run(string text) {
        var file = Path.Combine(Folder, About.Run); var utf = new UTF8Encoding(false);
        var info = new ProcessStartInfo { UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardInputEncoding = utf, StandardOutputEncoding = utf, WorkingDirectory = Folder };
        switch (Path.GetExtension(file).Low()) {
            case ".ps1": info.FileName = "powershell.exe"; foreach (var a in new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", file }) info.ArgumentList.Add(a); break;
            case ".py": info.FileName = "py.exe"; info.ArgumentList.Add(file); info.Environment["PYTHONIOENCODING"] = "utf-8"; break;
            default: info.FileName = file; break;
        }
        using var p = Process.Start(info);
        if (p == null) return null;
        using var stop = new CancellationTokenSource(3000);
        try {
            p.ErrorDataReceived += (_, _) => { }; p.BeginErrorReadLine();
            await p.StandardInput.WriteAsync(text.AsMemory(), stop.Token);
            p.StandardInput.Close();
            var made = await p.StandardOutput.ReadToEndAsync(stop.Token);
            await p.WaitForExitAsync(stop.Token);
            made = made.EndsWith("\r\n", StringComparison.Ordinal) ? made[..^2] : made.EndsWith('\n') ? made[..^1] : made;
            return p.ExitCode == 0 && made != "" ? made : null;
        } catch { try { p.Kill(true); } catch { } return null; }
    }
}
