using System.Diagnostics;
using System.IO.Compression;
using System.Net;
using System.Text;
using System.Windows.Threading;
namespace iMutter;

/// Gets the sound out of a link. Plain files are just downloaded. Video sites need yt-dlp, a separate free program that's only fetched if the person says so.
static class Links {
    public sealed class NeedsHelper : Exception;
    public sealed record Got(string File, string Title, string Folder, double Seconds = 0);
    private static string Folder => Path.Combine(Paths.Root, "yt-dlp");
    private static string Program => Path.Combine(Folder, "yt-dlp.exe");
    /// YouTube needs something that runs JavaScript, and Windows has nothing yt-dlp can use.
    private static string Script => Path.Combine(Folder, "qjs.exe");
    private static string Note => Path.Combine(Folder, "version.txt");
    private const string releases = "https://github.com/yt-dlp/yt-dlp/releases/";
    /// iMutter's own copy.
    public static bool OwnsHelper => File.Exists(Program);
    private static bool isGetting;
    private static readonly HashSet<string> media = [".mp3", ".m4a", ".wav", ".aac", ".flac", ".ogg", ".opus", ".wma", ".aif", ".aiff", ".mp4", ".mov", ".m4v", ".avi", ".mkv", ".webm", ".wmv", ".mpg", ".mpeg", ".3gp", ".ts", ".amr", ".caf"];
    public static bool IsMedia(string path) => media.Contains(Path.GetExtension(path).Low());
    public static string MediaFilter => "Sound and video|" + media.Select(m => "*" + m).Joined(";") + "|Everything|*.*";

    /// A link people can paste, with or without the https. Nil for anything that isn't on the internet.
    public static Uri? Read(string typed) => Command.Address(typed.Trim('<', '>', '"', '“', '”', ' ', '\n', '\r', '\t'));

    /// Pages that are one video, on the sites people watch them on.
    public static bool IsVideo(Uri page) {
        if (IsMedia(page.AbsolutePath)) return true;
        var place = Text.Rx(@"^(www|m|mobile|music)\.").Replace(page.Host, "") + page.PathAndQuery;
        return Phrase.Matches(@"^(youtube\.com/(watch\?(.*&)?v=|shorts/.|live/.)|youtu\.be/.|vimeo\.com/(.*/)?\d{5,}|tiktok\.com/@[^/]+/video/|twitch\.tv/(videos/|[^/]+/clip/)|clips\.twitch\.tv/.|dailymotion\.com/video/|ted\.com/talks/.|loom\.com/share/|streamable\.com/.|instagram\.com/(.*/)?reels?/.|facebook\.com/(watch/?\?|reel/|.*/videos/)|fb\.watch/.|bilibili\.com/video/|podcasts\.apple\.com/.*[?&]i=)", place);
    }

    public static async Task<Got> Get(Uri link, Action<string, double> progress, CancellationToken stop) {
        var folder = Paths.Make(Path.Combine(Path.GetTempPath(), "iMutter-" + Guid.NewGuid().ToString("N")));
        try {
            if (await Plain(link, folder, progress, stop) is { } got) return got;
            if (!OwnsHelper) throw new NeedsHelper();
            try { return await Helped(link, folder, progress, stop); } catch (Trouble) {
                // Video sites change all the time, and a newer yt-dlp usually knows about it.
                progress("Checking for a newer yt-dlp", 0);
                if (!await FetchHelper(_ => { }, stop, true)) throw;
                return await Helped(link, folder, progress, stop);
            }
        } catch { Clean(folder); throw; }
    }
    public static void Clean(string folder) { try { if (Directory.Exists(folder)) Directory.Delete(folder, true); } catch { if (folder != Folder && folder.StartsWith(Path.GetTempPath(), StringComparison.OrdinalIgnoreCase)) _ = Later(folder); } }
    /// Windows can hold on to a file for a moment after it was read.
    private static async Task Later(string folder) { for (int i = 0; i < 5; i++) { await Task.Delay(700); try { Directory.Delete(folder, true); return; } catch (DirectoryNotFoundException) { return; } catch { } } }

    /// The link itself is a sound or video file.
    private static async Task<Got?> Plain(Uri link, string folder, Action<string, double> progress, CancellationToken stop) {
        bool named = IsMedia(link.AbsolutePath); string? kind = null;
        try {
            using var soon = CancellationTokenSource.CreateLinkedTokenSource(stop); soon.CancelAfter(20_000);
            using var answer = await Fetch.Web.SendAsync(new(HttpMethod.Get, link), HttpCompletionOption.ResponseHeadersRead, soon.Token);
            kind = answer.Content.Headers.ContentType?.MediaType?.Low();
            if (named && !answer.IsSuccessStatusCode) throw new Trouble($"That link doesn’t work (error {(int)answer.StatusCode}).");
        } catch (Trouble) { throw; } catch (Exception) when (!stop.IsCancellationRequested) { throw new Trouble("Couldn’t open that link. Check it, and your internet."); }
        // A page that only looks like a file.
        if (kind?.StartsWith("text/", StringComparison.Ordinal) == true || kind?.Contains("mpegurl") == true || !(named || kind?.StartsWith("audio/", StringComparison.Ordinal) == true || kind?.StartsWith("video/", StringComparison.Ordinal) == true)) return null;
        progress("Downloading", 0);
        var end = named ? Path.GetExtension(link.AbsolutePath) : kind switch { "audio/mpeg" => ".mp3", "audio/wav" or "audio/x-wav" => ".wav", "audio/mp4" or "audio/x-m4a" => ".m4a", "video/webm" or "audio/webm" => ".webm", "audio/ogg" => ".ogg", _ => ".mp4" };
        var file = Path.Combine(folder, "sound" + end);
        await Fetch.Get(link.AbsoluteUri, file, 0, null, f => progress("Downloading", f), stop);
        return new(file, WebUtility.UrlDecode(link.Segments.LastOrDefault()?.Trim('/')) is { Length: > 0 } n ? n : link.Host, folder);
    }

    private static async Task<Got> Helped(Uri link, string folder, Action<string, double> progress, CancellationToken stop) {
        progress("Finding the sound", 0);
        List<string> say = ["--ignore-config", "--no-plugin-dirs", "--no-playlist", "--no-warnings", "--no-cache-dir", "--no-mtime", "--no-part", "--socket-timeout", "30", "--retries", "10", "--concurrent-fragments", "4",
            // Small sound that Windows can read. Speech doesn't need more.
            "-f", "ba[ext=m4a][abr>=40][abr<=80]/ba[ext=m4a]/ba[ext=mp3]/wa[acodec^=mp4a]/b[ext=mp4]/ba/b", "--print", "before_dl:TITLE %(title)s", "--print", "before_dl:LONG %(duration)s", "--no-simulate", "--progress", "--newline", "--progress-template", "download:PART %(progress._percent_str)s", "-o", Path.Combine(folder, "sound.%(ext)s")];
        if (File.Exists(Script)) say.AddRange(["--js-runtimes", "quickjs:" + Script]);
        say.AddRange(["--", link.AbsoluteUri]);
        var info = new ProcessStartInfo(Program) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8, WorkingDirectory = folder };
        foreach (var s in say) info.ArgumentList.Add(s);
        info.Environment["PYTHONUTF8"] = "1"; info.Environment["PYTHONUNBUFFERED"] = "1";
        string title = link.Host; double seconds = 0; Process p;
        try { p = Process.Start(info)!; } catch { throw new Trouble("yt-dlp didn’t start. Remove it in Settings and get it again."); }
        Native.Tie(p);
        using var ends = stop.Register(() => { try { p.Kill(true); } catch { } });
        var bad = p.StandardError.ReadToEndAsync();
        while (await p.StandardOutput.ReadLineAsync() is { } line) {
            if (line.StartsWith("TITLE ", StringComparison.Ordinal)) title = line[6..]; else if (line.StartsWith("LONG ", StringComparison.Ordinal)) double.TryParse(line[5..], out seconds); else if (line.StartsWith("PART ", StringComparison.Ordinal) && double.TryParse(line[5..].Trim(' ', '%'), out var f)) progress("Downloading", f / 100);
        }
        var said = await bad; await p.WaitForExitAsync(CancellationToken.None);
        stop.ThrowIfCancellationRequested();
        var file = Directory.GetFiles(folder, "sound.*").FirstOrDefault();
        if (p.ExitCode != 0 || file == null) { var why = said.Split('\n').LastOrDefault(l => l.Contains("ERROR")) ?? ""; Main.Report(new Trouble($"yt-dlp ({p.ExitCode}): {why.Trim()}")); throw new Trouble(Explain(why)); }
        return new(file, title, folder, seconds);
    }

    public static string Explain(string problem) {
        foreach (var (sign, why) in new[] { ("private video|members-only|join this channel", "That video is private."), ("sign in to confirm your age|age.restricted", "That video is only for signed-in adults, so iMutter can’t get it."), ("not a bot|too many requests|429", "The site is blocking downloads right now. Try again later."), ("live event|is live|premieres in", "That video is live or hasn’t started yet."), ("unsupported url|no video|no media", "There’s no video iMutter can find on that page."),
            ("log ?in|sign ?in|cookies|password", "You need to be signed in to see that video, so iMutter can’t get it."), ("drm", "That video is copy-protected."), ("unavailable|removed|not exist|404", "That video isn’t there any more."), ("getaddrinfo|resolve|timed out|network|connection", "The internet connection didn’t work. Try again.") }) if (Phrase.Matches(sign, problem)) return why;
        return "Couldn’t get the sound from that link.";
    }

    /// Gets yt-dlp from its own GitHub page and checks it. True if something new was installed.
    public static async Task<bool> FetchHelper(Action<double> progress, CancellationToken stop, bool onlyIfNewer = false) {
        if (isGetting) return false;
        isGetting = true;
        var fresh = Path.Combine(Paths.Root, "yt-dlp-new");
        try {
            // The newest version's page has its number in the address.
            using var page = await Fetch.Web.GetAsync(releases + "latest", HttpCompletionOption.ResponseHeadersRead, stop);
            var version = page.RequestMessage?.RequestUri?.Segments.Last().Trim('/') ?? "";
            if (!Phrase.Matches(@"^[\d.]{8,20}$", version)) throw new Trouble("GitHub isn’t answering. Try again later.");
            if (onlyIfNewer && File.Exists(Note) && File.ReadAllText(Note).Trim() == version) return false;
            var sums = await Fetch.Web.GetStringAsync($"{releases}download/{version}/SHA2-256SUMS", stop);
            var row = sums.Split('\n').FirstOrDefault(l => l.TrimEnd().EndsWith(" yt-dlp.exe", StringComparison.Ordinal))?.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            if (row is not { Length: 2 }) throw new Trouble("The download changed. iMutter needs an update for this.");
            Clean(fresh); Paths.Make(fresh);
            await Fetch.Get($"{releases}download/{version}/yt-dlp.exe", Path.Combine(fresh, "yt-dlp.exe"), 0, row[0], f => progress(f * 0.92), stop);
            await Fetch.Get("https://github.com/quickjs-ng/quickjs/releases/download/v0.19.0/qjs-windows-x86_64.exe", Path.Combine(fresh, "qjs.exe"), 1979896, "b1315b129faab4fd7fa466946289f33446917476e86cbb5ad523124318e6628c", f => progress(0.92 + f * 0.08), stop);
            File.WriteAllText(Path.Combine(fresh, "version.txt"), version);
            Clean(Folder);
            // The virus scanner can still be looking at it.
            for (int i = 0; ; i++) try { Directory.Move(fresh, Folder); break; } catch (Exception e) when (i < 20 && e is IOException or UnauthorizedAccessException) { await Task.Delay(500, stop); }
            return true;
        } catch (HttpRequestException) { throw new Trouble("Couldn’t reach GitHub. Check your internet."); } finally { isGetting = false; Clean(fresh); }
    }
    public static void RemoveHelper() => Clean(Folder);
}

/// Turns a sound or video file, or a link to one, into text.
sealed class Transcriber {
    public static readonly Transcriber Shared = new();
    public enum Stage { Empty, Working, Done, NeedsHelper, Failed }
    public Stage State { get; private set; } = Stage.Empty;
    public string Link = "", Name = "", Doing = "", Words = "", Note = "", Why = "";
    public double Progress { get; private set; }
    public event Action? Changed;
    private CancellationTokenSource? work;
    public bool IsWorking => State == Stage.Working;
    /// For checks: as if that much had been heard.
    public void Pretend(string words, double f) { (Words, Progress) = (words, f); Tell(); }
    private void Tell() => Changed?.Invoke();

    public static void Open() => SettingsWindow.Show("transcribe");
    public void Clear() { work?.Cancel(); State = Stage.Empty; Link = Name = Words = Note = Why = ""; Progress = 0; Tell(); }

    /// Stops right away, and keeps the text there is so far.
    public void Stop() {
        if (!IsWorking) return;
        work?.Cancel(); var link = Link;
        if (Words == "") { Clear(); Link = link; Tell(); return; }
        Note = $"Stopped at {Math.Round(Progress * 100)}%, {Phrase.Words(Words).Count:N0} words"; State = Stage.Done; Tell();
    }
    public void Choose() { var d = new Microsoft.Win32.OpenFileDialog { Title = "Choose a sound or video file.", Filter = Links.MediaFilter }; if (d.ShowDialog() == true) ShowFile(d.FileName); }
    public void ShowFile(string file) { Open(); Start(Path.GetFileName(file), stop => Read(file, stop)); }
    public void Show(string link) {
        Open(); Link = link;
        if (Links.Read(link) is not { } url) { State = Stage.Failed; Why = "That isn’t a link."; Words = ""; Tell(); return; }
        Start(url.Host, async stop => {
            Links.Got got;
            try { got = await Links.Get(url, (what, f) => Main.Post(() => { if (stop.IsCancellationRequested) return; Doing = what; Progress = f; Tell(); }), stop); } catch (Links.NeedsHelper) { State = Stage.NeedsHelper; Tell(); return; }
            try { Name = got.Title; await Read(got.File, stop, got.Seconds); } finally { Links.Clean(got.Folder); }
        });
    }
    public void GetHelper() {
        var link = Link;
        Start("Getting yt-dlp", async stop => { Doing = "Downloading"; Tell(); await Links.FetchHelper(f => Main.Post(() => { Progress = f; Tell(); }), stop); Main.Post(() => Show(link)); });
    }
    private async Task Read(string file, CancellationToken stop, double length = 0) {
        Doing = "Transcribing"; Progress = 0; Words = ""; Tell();
        var from = DateTime.Now; using var sound = Sound.Open(file);
        // A fast PC can hear faster than a window can draw, so only the newest is shown, and only when there's time.
        (string Text, double Progress) last = ("", 0); int isComing = 0; var gate = new Lock();
        await SoundFile.Transcribe(sound.Parts(stop), sound.Seconds > 0 ? sound.Seconds : length, (text, f) => {
            lock (gate) last = (text, f);
            if (Interlocked.Exchange(ref isComing, 1) == 0) Main.Thread.BeginInvoke(DispatcherPriority.Background, () => { Interlocked.Exchange(ref isComing, 0); if (stop.IsCancellationRequested) return; lock (gate) (Words, Progress) = last; Tell(); });
        }, stop);
        await Main.Settle();
        stop.ThrowIfCancellationRequested();
        if (Words == "") { State = Stage.Failed; Why = "Nobody’s talking in this one."; Tell(); return; }
        Note = $"{Phrase.Words(Words).Count:N0} words in {(DateTime.Now - from).TotalSeconds:0.0} seconds"; State = Stage.Done; Tell();
    }
    public async void Start(string name, Func<CancellationToken, Task> job) {
        work?.Cancel(); var mine = work = new();
        State = Stage.Working; Name = name; Words = Note = Why = ""; Progress = 0; Doing = "Opening"; Tell();
        // Hours of video take a while, and the PC shouldn't fall asleep in the middle.
        Native.SetThreadExecutionState(0x80000001);
        try { await job(mine.Token); } catch (OperationCanceledException) { } catch (Exception e) { if (e is not Trouble) Main.Report(e); if (!mine.IsCancellationRequested) { State = Stage.Failed; Why = e is Trouble ? e.Message : "iMutter can’t read that file."; Tell(); } }
        if (work == mine) Native.SetThreadExecutionState(0x80000000);
    }

    /// Reads any file Windows can play, a bit at a time.
    public sealed class Sound : IDisposable {
        private readonly NAudio.Wave.WaveStream from; private readonly NAudio.Wave.ISampleProvider mono;
        public double Seconds { get; private set; }
        private Sound(NAudio.Wave.WaveStream f) {
            from = f; Seconds = f.TotalTime.TotalSeconds; var s = NAudio.Wave.WaveExtensionMethods.ToSampleProvider(f);
            if (s.WaveFormat.Channels > 1) s = new Down(s);
            mono = s.WaveFormat.SampleRate == 16000 ? s : new NAudio.Wave.SampleProviders.WdlResamplingSampleProvider(s, 16000);
        }
        public static Sound Open(string file) { try { var s = new Sound(new NAudio.Wave.MediaFoundationReader(file, new() { RequestFloatOutput = true })); if (s.Seconds <= 0) s.Seconds = Pieces(file); return s; } catch { throw new Trouble(Path.GetExtension(file).Low() is ".ogg" or ".opus" or ".mkv" or ".webm" ? "Windows can’t read that kind of file. An MP3 or MP4 works." : "iMutter can’t read that file."); } }
        /// Video sites cut their sound into pieces, and Windows doesn't add up how long those are. There's a list of them in the file.
        private static double Pieces(string file) {
            try {
                using var f = new BinaryReader(File.OpenRead(file)); long end = f.BaseStream.Length; double all = 0;
                uint Int() => System.Buffers.Binary.BinaryPrimitives.ReverseEndianness(f.ReadUInt32()); int Short() => System.Buffers.Binary.BinaryPrimitives.ReverseEndianness(f.ReadUInt16());
                for (long at = 0; at + 8 <= end;) {
                    f.BaseStream.Position = at; long size = Int(); var kind = Encoding.ASCII.GetString(f.ReadBytes(4));
                    if (size == 1) size = (long)Int() << 32 | Int(); else if (size == 0) break;
                    if (size < 8) break;
                    if (kind == "sidx") {
                        int version = f.ReadByte(); f.ReadBytes(3); Int(); double rate = Int(); f.ReadBytes(version == 0 ? 8 : 16); Short(); long sum = 0;
                        for (int n = Short(); n > 0; n--) { bool isList = (Int() & 0x80000000) != 0; uint time = Int(); Int(); if (!isList) sum += time; }
                        if (rate > 0) all += sum / rate;
                    }
                    // The list comes before the sound itself.
                    if (kind == "moof" && all > 0) break;
                    at += size;
                }
                return all;
            } catch { return 0; }
        }
        public async IAsyncEnumerable<float[]> Parts([System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken stop) {
            while (!stop.IsCancellationRequested) {
                var part = await Task.Run(() => { var b = new float[16000 * 5]; int got = 0; while (got < b.Length) { int n = mono.Read(b.AsSpan(got)); if (n == 0) break; got += n; } return b[..got]; }, stop);
                if (part.Length == 0) yield break;
                yield return part;
            }
        }
        public void Dispose() => from.Dispose();
        private sealed class Down(NAudio.Wave.ISampleProvider s) : NAudio.Wave.ISampleProvider {
            private float[] all = []; public NAudio.Wave.WaveFormat WaveFormat { get; } = NAudio.Wave.WaveFormat.CreateIeeeFloatWaveFormat(s.WaveFormat.SampleRate, 1);
            public int Read(Span<float> to) { int c = s.WaveFormat.Channels, want = to.Length * c; if (all.Length < want) all = new float[want]; int n = s.Read(all.AsSpan(0, want)) / c; for (int i = 0; i < n; i++) { float x = 0; for (int k = 0; k < c; k++) x += all[i * c + k]; to[i] = x / c; } return n; }
        }
    }
}
