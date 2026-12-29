using System.Diagnostics;
using System.Net;
using System.Net.Http.Json;
using System.Net.Sockets;
using System.Text.Json;
namespace iMutter;

/// Something went wrong, in words the person can read.
public sealed class Trouble(string message) : Exception(message);

/// Runs the language model in a private llama.cpp server that only this app can talk to.
public sealed class LanguageModel {
    public static readonly LanguageModel Shared = new();
    /// Ties the server to this app, so it can't stay behind after a crash. Windows does that with a job.
    public static Action<Process> Tie = _ => { };

    private readonly SemaphoreSlim gate = new(1, 1);
    private readonly HttpClient http = new(new SocketsHttpHandler { UseProxy = false }) { Timeout = TimeSpan.FromSeconds(90) };
    private volatile Process? process; private volatile string? address; private string key = ""; private volatile string? warmFor;
    private long lastUse = Environment.TickCount64; private int asking;
    /// The graphics card couldn't take it, so it runs on the processor.
    public bool IsSlow { get; private set; }
    private long slowSince;

    /// PCs with 8 GB have little to spare, so the model is unloaded sooner there.
    public static readonly bool IsSmallPc = GC.GetGCMemoryInfo().TotalAvailableMemoryBytes <= 9L << 30;
    public static bool IsDownloaded => File.Exists(Paths.Gemma) && Program != null;
    public bool IsLoaded => address != null && process is { HasExited: false };
    public int? ProcessId => IsLoaded ? process?.Id : null;

    public static string? Program => new[] { Path.Combine(AppContext.BaseDirectory, "engine", "llama-server.exe"), Path.Combine(Paths.Engine, "llama-server.exe"), Path.Combine(Paths.Engine, "llama-server"), "/opt/homebrew/bin/llama-server" }.FirstOrDefault(File.Exists);

    public async Task Load() {
        if (IsLoaded) return;
        await gate.WaitAsync();
        try {
            if (IsLoaded) return;
            Unload();
            if (!File.Exists(Paths.Gemma)) throw new Trouble("The language model isn’t downloaded yet.");
            if (Program is not string program) throw new Trouble("The model runner isn’t downloaded yet.");
            // A game can fill the card for a while, so it gets another chance later.
            if (!IsSlow || Environment.TickCount64 - slowSince > 600_000) { if (await Start(program, true)) { IsSlow = false; return; } slowSince = Environment.TickCount64; }
            // Old graphics drivers can fail in all kinds of ways. The processor always works.
            if (await Start(program, false)) { IsSlow = true; return; }
            throw new Trouble("The language model didn’t start.");
        } finally { gate.Release(); }
    }

    private async Task<bool> Start(string program, bool onCard) {
        int port = FreePort(); var url = $"http://127.0.0.1:{port}/";
        key = Guid.NewGuid().ToString("N");
        var info = new ProcessStartInfo(program) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true, WorkingDirectory = Path.GetDirectoryName(program)! };
        string[] args = ["-m", Paths.Gemma, "--host", "127.0.0.1", "--port", port.ToString(), "-c", "8192", "-cram", "256", "-np", "1", "--jinja", "--reasoning-budget", "0", "--no-webui",
            // Cleaned text is mostly the same words again, so guessing the next few from what was said makes answers twice as quick.
            "--spec-type", "ngram-simple", "--spec-ngram-simple-size-n", "1", "--spec-ngram-simple-size-m", "5",
            .. onCard ? new[] { "-ngl", "99", "-fa", "on", "-ub", "256" } : ["-ngl", "0", "--device", "none", "-t", Math.Clamp(Environment.ProcessorCount / 2, 2, 8).ToString()]];
        foreach (var a in args) info.ArgumentList.Add(a);
        info.Environment["LLAMA_API_KEY"] = key;
        Process made;
        try { made = Process.Start(info)!; } catch { return false; }
        // Its messages are thrown away, but somebody has to read them or it gets stuck.
        made.OutputDataReceived += (_, _) => { }; made.ErrorDataReceived += (_, e) => { if (e.Data != null) LastWords = e.Data; };
        made.BeginOutputReadLine(); made.BeginErrorReadLine();
        try { Tie(made); } catch { }
        process = made;
        var clock = Stopwatch.StartNew();
        while (clock.Elapsed < TimeSpan.FromSeconds(120) && !made.HasExited) {
            try { using var r = await http.GetAsync(url + "health"); if (r.StatusCode == HttpStatusCode.OK) { address = url; Interlocked.Exchange(ref lastUse, Environment.TickCount64); return true; } } catch { }
            await Task.Delay(50);
        }
        Unload();
        return false;
    }
    /// The last thing the server said, for finding out what went wrong.
    public string LastWords { get; private set; } = "";

    public void Unload() {
        var old = process;
        process = null; address = null; warmFor = null;
        if (old == null) return;
        try { if (!old.HasExited) old.Kill(true); } catch { }
        old.Dispose();
    }
    public void UnloadIfIdle(double seconds) { if (IsLoaded && asking == 0 && Environment.TickCount64 - Interlocked.Read(ref lastUse) > seconds * 1000) Unload(); }

    /// The model remembers one set of instructions at a time.
    public async Task WarmUp(List<Msg> prompt, string kind = "clean") {
        await Load();
        if (warmFor == kind) return;
        warmFor = kind;
        try { await Ask([.. prompt, new("user", "Hi.")], 8); } catch { }
    }

    private sealed record Kwargs(bool enable_thinking);
    public async Task<string> Ask(List<Msg> messages, int longest, CancellationToken stop = default) {
        Interlocked.Increment(ref asking);
        try {
            await Load();
            if (address is not string url) throw new Trouble("The language model isn’t running.");
            using var request = new HttpRequestMessage(HttpMethod.Post, url + "v1/chat/completions");
            request.Headers.Authorization = new("Bearer", key);
            var body = new { messages = messages.Select(m => new { role = m.Role, content = m.Content }), temperature = 0, max_tokens = longest, cache_prompt = true, chat_template_kwargs = new Kwargs(false) };
            request.Content = JsonContent.Create(body);
            using var response = await http.SendAsync(request, stop);
            if (response.StatusCode != HttpStatusCode.OK) throw new Trouble("The language model gave no answer.");
            using var json = await JsonDocument.ParseAsync(await response.Content.ReadAsStreamAsync(stop), cancellationToken: stop);
            var choice = json.RootElement.GetProperty("choices")[0];
            if (choice.TryGetProperty("finish_reason", out var why) && why.GetString() == "length") throw new Trouble("The answer ran too long.");
            return (choice.GetProperty("message").GetProperty("content").GetString() ?? "").Trim();
        } finally { Interlocked.Decrement(ref asking); Interlocked.Exchange(ref lastUse, Environment.TickCount64); }
    }

    private static int FreePort() { using var l = new TcpListener(IPAddress.Loopback, 0); l.Start(); return ((IPEndPoint)l.LocalEndpoint).Port; }
}
