using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
namespace iMutter;

/// One big download with progress. What's there so far stays on the disk, so it can carry on later, even after a restart.
static class Fetch {
    public static readonly HttpClient Web = Make();
    private static HttpClient Make() { var w = new HttpClient(new SocketsHttpHandler { AutomaticDecompression = DecompressionMethods.All, ConnectTimeout = TimeSpan.FromSeconds(20), PooledConnectionLifetime = TimeSpan.FromMinutes(5) }) { Timeout = Timeout.InfiniteTimeSpan }; w.DefaultRequestHeaders.UserAgent.ParseAdd("iMutter"); return w; }

    /// `size` and `sum` are what the file has to be. Without them, anything that arrives completely is fine.
    public static async Task Get(string url, string to, long size, string? sum, Action<double> progress, CancellationToken stop, Action? checking = null) {
        var part = to + ".part"; Paths.Make(Path.GetDirectoryName(to)!);
        Exception? last = null;
        for (int round = 0; round < 6; round++) {
            if (round > 0) await Task.Delay(Math.Min(1000 << round, 15000), stop);
            try {
                long have = File.Exists(part) ? new FileInfo(part).Length : 0;
                if (size > 0 && have > size) { Paths.Delete(part); have = 0; }
                if (size == 0 || have < size) {
                    if (size > 0 && Room(to) is long room && room < size - have + 300_000_000) throw new Trouble($"There isn’t enough space. iMutter needs {Size(size - have)}.");
                    using var ask = new HttpRequestMessage(HttpMethod.Get, url);
                    if (size == 0) { Paths.Delete(part); have = 0; } else if (have > 0) ask.Headers.Range = new RangeHeaderValue(have, null);
                    using var answer = await Web.SendAsync(ask, HttpCompletionOption.ResponseHeadersRead, stop);
                    if (!answer.IsSuccessStatusCode) throw new Trouble($"The download didn’t work (error {(int)answer.StatusCode}). Try again later.");
                    if (have > 0 && answer.StatusCode != HttpStatusCode.PartialContent) { Paths.Delete(part); have = 0; }
                    long all = size > 0 ? size : answer.Content.Headers.ContentLength is long l ? l + have : 0;
                    await using var from = await answer.Content.ReadAsStreamAsync(stop);
                    await using var file = new FileStream(part, FileMode.Append, FileAccess.Write, FileShare.Read, 1 << 20);
                    var buffer = new byte[1 << 18]; long told = 0;
                    while (true) {
                        // A connection that has gone quiet is over, even if nobody says so.
                        using var quiet = CancellationTokenSource.CreateLinkedTokenSource(stop); quiet.CancelAfter(45_000);
                        int n; try { n = await from.ReadAsync(buffer, quiet.Token); } catch (OperationCanceledException) when (!stop.IsCancellationRequested) { throw new IOException("quiet"); }
                        if (n == 0) break;
                        await file.WriteAsync(buffer.AsMemory(0, n), stop);
                        have += n;
                        if (Environment.TickCount64 - told > 100) { told = Environment.TickCount64; if (all > 0) progress(Math.Min(1, (double)have / all)); round = 0; }
                    }
                    if (all > 0 && have < all) throw new IOException("short");
                }
                if (sum != null) { checking?.Invoke(); if (await Hash(part, stop) != sum.Low()) { Paths.Delete(part); throw new Trouble("The download was damaged. Try again."); } }
                File.Move(part, to, true);
                return;
            } catch (OperationCanceledException) { throw; } catch (Trouble) { throw; } catch (Exception e) { last = e; }
        }
        throw last is IOException { HResult: unchecked((int)0x80070070) } ? new Trouble("The disk is full.") : new Trouble("The download stopped. Check your internet, then try again. It carries on where it was.");
    }

    public static long? Room(string at) { try { return new DriveInfo(Path.GetPathRoot(Path.GetFullPath(at))!).AvailableFreeSpace; } catch { return null; } }
    public static string Size(long b) => b >= 1_000_000_000 ? $"{b / 1e9:0.0} GB" : $"{Math.Max(1, b / 1_000_000)} MB";
    public static async Task<string> Hash(string file, CancellationToken stop = default) { await using var f = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, true); return Convert.ToHexString(await SHA256.HashDataAsync(f, stop)).Low(); }
}

/// Gets the models the first time. They come straight from Hugging Face and are checked before use.
sealed class Downloads {
    public static readonly Downloads Shared = new();
    public enum Kind { Missing, Downloading, Checking, Ready, Failed }
    public readonly record struct Status(Kind Kind, double Progress = 0, string Why = "");
    public event Action? Changed;
    public Status Speech { get; private set; } = new(SpeechEngine.IsDownloaded ? Kind.Ready : Kind.Missing);
    public Status Language { get; private set; } = new(LanguageModel.IsDownloaded ? Kind.Ready : Kind.Missing);
    public Status VoiceModel { get; private set; } = new(Voice.HasModel ? Kind.Ready : Kind.Missing);
    public bool IsReady => Speech.Kind == Kind.Ready && Language.Kind == Kind.Ready;
    private static bool IsBusy(Status s) => s.Kind is Kind.Downloading or Kind.Checking;
    public bool IsDownloading => IsBusy(Speech) || IsBusy(Language);
    /// Something is left that nobody has started.
    public bool CanStart => new[] { Speech, Language }.Any(s => s.Kind != Kind.Ready && !IsBusy(s));

    private const string speechFrom = "https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/";
    private static readonly (string Name, long Size, string Sum)[] speechFiles = [("encoder.int8.onnx", 652282309, "928beda4b0aeebed5f577a60d7047a798228073fc3d32782ed3e7526f5760353"), ("decoder.int8.onnx", 7257753, "4d097bae3bac5c96018d5293ba39f1b657296102b142affda40378f38b020f41"), ("joiner.int8.onnx", 1739080, "77a29f3e5ac7d37074e0af465391b80f314015d5b97f0f90c6c7767f1d56f428"), ("tokens.txt", 9384, "")];
    private const string gemma = "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/main/gemma-4-E4B_q4_0-it.gguf", gemmaSum = "676c35070db6dbe52f93e9c864ee0fba4eddea94b9c875d9cb10daff453fbaee";
    private const long gemmaSize = 5_154_941_280;
    private const string voiceFrom = "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/" + Voice.ModelName;
    private CancellationTokenSource? speechStop, languageStop;

    private void Put(Action change) { Main.Post(() => { change(); Changed?.Invoke(); }); }

    public void GetAll() { GetSpeech(); GetLanguage(); }

    public async void GetSpeech() {
        if (Speech.Kind == Kind.Ready || IsBusy(Speech)) return;
        var mine = speechStop = new(); void Tell(Status s) => Put(() => { if (speechStop == mine) Speech = s; });
        Speech = new(Kind.Downloading); Changed?.Invoke();
        try {
            double all = speechFiles.Sum(f => f.Size), done = 0;
            foreach (var (name, size, sum) in speechFiles) {
                var to = Path.Combine(Paths.Speech, name);
                if (!File.Exists(to) || new FileInfo(to).Length != size) await Fetch.Get(speechFrom + name, to, size, sum == "" ? null : sum, f => Tell(new(Kind.Downloading, (done + f * size) / all)), mine.Token);
                done += size;
            }
            Tell(new(SpeechEngine.IsDownloaded ? Kind.Ready : Kind.Failed, 0, "The download was incomplete. Try again."));
            await SpeechEngine.Shared.Load();
        } catch (OperationCanceledException) { } catch (Exception e) { Tell(new(Kind.Failed, 0, e is Trouble ? e.Message : "The download didn’t work. Try again.")); }
    }
    /// Stops, and keeps what's there so far. Downloading again carries on from it.
    public void CancelSpeech() { if (Speech.Kind != Kind.Downloading) return; speechStop?.Cancel(); speechStop = null; Speech = new(Kind.Missing); Changed?.Invoke(); }

    public async void GetLanguage() {
        if (Language.Kind == Kind.Ready || IsBusy(Language)) return;
        var mine = languageStop = new(); void Tell(Status s) => Put(() => { if (languageStop == mine) Language = s; });
        Language = new(Kind.Checking); Changed?.Invoke();
        try {
            if (!await Task.Run(() => Adopt(mine.Token))) {
                Tell(new(Kind.Downloading));
                await Fetch.Get(gemma, Paths.Gemma, gemmaSize, gemmaSum, f => Tell(new(Kind.Downloading, f)), mine.Token, () => Tell(new(Kind.Checking)));
            }
            Tell(new(LanguageModel.IsDownloaded ? Kind.Ready : Kind.Failed, 0, "Part of iMutter is missing. Install it again."));
        } catch (OperationCanceledException) { } catch (Exception e) { Tell(new(Kind.Failed, 0, e is Trouble ? e.Message : "The download didn’t work. Try again.")); }
    }
    public void CancelLanguage() { if (!IsBusy(Language)) return; languageStop?.Cancel(); languageStop = null; Language = new(Kind.Missing); Changed?.Invoke(); }

    /// Looks where Hugging Face, LM Studio, llama.cpp and Ollama keep their models, so nobody downloads five gigabytes twice. Only the exact same file counts.
    private static async Task<bool> Adopt(CancellationToken stop) {
        var home = Paths.Pretend("IMUTTER_ELSEWHERE") ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        List<string> all = [Path.Combine(home, ".ollama", "models", "blobs", "sha256-" + gemmaSum)];
        if (Environment.GetEnvironmentVariable("OLLAMA_MODELS") is { Length: > 0 } o) all.Add(Path.Combine(o, "blobs", "sha256-" + gemmaSum));
        foreach (var folder in new[] { Path.Combine(home, ".cache", "huggingface", "hub"), Path.Combine(home, ".lmstudio", "models"), Path.Combine(home, ".cache", "lm-studio", "models"), Path.Combine(home, "AppData", "Local", "llama.cpp") })
            try { if (Directory.Exists(folder)) all.AddRange(Directory.EnumerateFiles(folder, "*", new EnumerationOptions { RecurseSubdirectories = true, MaxRecursionDepth = 6, IgnoreInaccessible = true })); } catch { }
        foreach (var one in all) try {
            var real = new FileInfo(one); if (!real.Exists) continue;
            var file = real.ResolveLinkTarget(true)?.FullName ?? one;
            if (new FileInfo(file).Length != gemmaSize || await Fetch.Hash(file, stop) != gemmaSum) continue;
            Paths.Delete(Paths.Gemma);
            // Both names for the same file, so it takes no extra space. Only works on the same disk.
            if (!Native.CreateHardLinkW(Paths.Gemma, file, 0)) { if (Fetch.Room(Paths.Gemma) is long room && room < gemmaSize + 1_000_000_000) continue; var copy = Paths.Gemma + ".part"; File.Copy(file, copy, true); File.Move(copy, Paths.Gemma, true); }
            return true;
        } catch (OperationCanceledException) { throw; } catch { }
        return false;
    }

    /// The small model that recognizes a voice. Only needed for "Only my voice".
    public async Task<bool> GetVoice() {
        if (Voice.HasModel) return true;
        VoiceModel = new(Kind.Downloading); Changed?.Invoke();
        try { await Fetch.Get(voiceFrom, Voice.ModelPath, 26530589, "ce2c5db3fb2c438f1d58de35577c951bc27ea0d41ef74968de4a480a1a59e39b", f => Put(() => { if (VoiceModel.Kind == Kind.Downloading) VoiceModel = new(Kind.Downloading, f); }), default); Put(() => VoiceModel = new(Kind.Ready)); return true; } catch (Exception e) { Put(() => VoiceModel = new(Kind.Failed, 0, e is Trouble ? e.Message : "The download didn’t work. Try again.")); return false; }
    }

    // MARK: Removing them. They can always be downloaded again

    public async Task RemoveSpeech() {
        if (Dictation.Shared.IsActive) Dictation.Shared.Cancel(true);
        if (Transcriber.Shared.IsWorking) Transcriber.Shared.Stop();
        CancelSpeech(); Speech = new(Kind.Checking); Changed?.Invoke();
        await SpeechEngine.Shared.Unload();
        foreach (var f in SpeechEngine.Files) await Gone(Path.Combine(Paths.Speech, f));
        Speech = SpeechEngine.IsDownloaded ? new(Kind.Ready) : new(Kind.Missing); Changed?.Invoke();
    }
    public async Task RemoveLanguage() {
        if (Dictation.Shared.IsActive) Dictation.Shared.Cancel(true);
        CancelLanguage(); Language = new(Kind.Checking); Changed?.Invoke();
        LanguageModel.Shared.Unload();
        await Gone(Paths.Gemma);
        Language = LanguageModel.IsDownloaded ? new(Kind.Ready) : new(Kind.Missing); Changed?.Invoke();
    }
    public async Task RemoveAll() {
        await RemoveSpeech(); await RemoveLanguage();
        if (Voice.HasModel) { await Voice.Unload(); await Gone(Voice.ModelPath); VoiceModel = Voice.HasModel ? new(Kind.Ready) : new(Kind.Missing); Changed?.Invoke(); }
    }
    /// Windows won't delete a file that something still has open, so it's tried for a while. Half a download goes too.
    private static async Task Gone(string file) { for (int i = 0; i < 30; i++) { Paths.Delete(file); Paths.Delete(file + ".part"); if (!File.Exists(file) && !File.Exists(file + ".part")) return; await Task.Delay(100); } }
    /// What they take up, or nothing if there aren't any.
    public static long Space { get { try { return new[] { Paths.Speech, Paths.Voice, Path.GetDirectoryName(Paths.Gemma)! }.Distinct().Where(Directory.Exists).SelectMany(d => Directory.GetFiles(d)).Distinct().Where(f => f.EndsWith(".onnx", StringComparison.Ordinal) || f.EndsWith(".gguf", StringComparison.Ordinal) || f.EndsWith(".part", StringComparison.Ordinal)).Sum(f => new FileInfo(f).Length); } catch { return 0; } } }
}
