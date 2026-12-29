using System.Runtime.InteropServices;
using NAudio.CoreAudioApi;
using NAudio.Wave;
using NAudio.Wave.SampleProviders;
namespace iMutter;
using Purpose = NAudio.CoreAudioApi.Role;

/// Collects 16 kHz mono sound from the chosen microphone.
sealed class Microphone {
    private readonly Lock gate = new(); private readonly SemaphoreSlim turn = new(1, 1);
    private WasapiCapture? capture; private MMDevice? used; private readonly List<float> fresh = []; private float smoothed; private string device = ""; private int round;
    /// For checks: sound from a file instead.
    public static Func<float[]>? Feed; private bool feedIsOn;

    /// Current loudness, 0 to 1.
    public float Level { get { lock (gate) return smoothed; } }
    /// Sound since the last call.
    public float[] Take() {
        if (Feed != null) { var s = Feed(); return feedIsOn ? s : []; }
        lock (gate) { float[] o = [.. fresh]; fresh.Clear(); return o; }
    }

    public async Task Start(string id) {
        if (Feed != null) { Feed(); feedIsOn = true; return; }
        int mine = Interlocked.Increment(ref round);
        await turn.WaitAsync();
        try {
            lock (gate) { fresh.Clear(); smoothed = 0; }
            device = id;
            await Task.Run(() => { TearDown(); if (mine == round) Run(mine); });
        } finally { turn.Release(); }
    }

    public async void Stop() {
        feedIsOn = false; int mine = Interlocked.Increment(ref round);
        await turn.WaitAsync();
        try { if (mine == round) await Task.Run(TearDown); lock (gate) smoothed = 0; } catch { } finally { turn.Release(); }
    }

    private void TearDown() {
        var old = capture; capture = null;
        if (old != null) { try { old.StopRecording(); } catch { } try { old.Dispose(); } catch { } }
        try { used?.Dispose(); } catch { } used = null;
    }

    private void Run(int mine) {
        var input = AudioDevices.Input(device) ?? throw new Trouble("No microphone found.");
        var c = new WasapiCapture(input, true, 40);
        var format = c.WaveFormat;
        // Everything goes in as it comes, and comes out as 16,000 mono samples a second.
        var pipe = new BufferedWaveProvider(format) { ReadFully = false, DiscardOnBufferOverflow = true };
        ISampleProvider sound = pipe.ToSampleProvider();
        if (format.Channels > 1) sound = new Mono(sound);
        if (format.SampleRate != 16000) sound = new WdlResamplingSampleProvider(sound, 16000);
        var chunk = new float[16000];
        c.DataAvailable += (_, e) => {
            if (mine != round) return;
            pipe.AddSamples(e.Buffer, 0, e.BytesRecorded);
            int n;
            while ((n = sound.Read(chunk.AsSpan(0, 1600))) > 0) Append(chunk.AsSpan(0, n));
        };
        c.RecordingStopped += async (_, e) => {
            // Unplugged. Carry on with whatever is there now.
            if (e.Exception == null || mine != round) return;
            await turn.WaitAsync();
            try { if (mine == round) await Task.Run(() => { TearDown(); device = ""; Run(mine); }); } catch { } finally { turn.Release(); }
        };
        (used, capture) = (input, c);
        c.StartRecording();
    }

    private void Append(ReadOnlySpan<float> s) {
        float sum = 0; foreach (var x in s) sum += x * x;
        float loud = MathF.Sqrt(sum / s.Length);
        // Roughly -50 to -15 dB as 0 to 1, rising fast and falling slowly.
        float target = Math.Clamp((20 * MathF.Log10(Math.Max(loud, 1e-6f)) + 50) / 35, 0, 1);
        lock (gate) { fresh.AddRange(s); smoothed += (target - smoothed) * (target > smoothed ? 0.6f : 0.15f); if (fresh.Count > 16000 * 600) fresh.RemoveRange(0, 16000 * 60); }
    }

    /// The average of all channels, however many there are.
    private sealed class Mono(ISampleProvider from) : ISampleProvider {
        private float[] all = [];
        public WaveFormat WaveFormat { get; } = WaveFormat.CreateIeeeFloatWaveFormat(from.WaveFormat.SampleRate, 1);
        public int Read(Span<float> to) {
            int n = from.WaveFormat.Channels, want = to.Length * n;
            if (all.Length < want) all = new float[want];
            int got = from.Read(all.AsSpan(0, want)) / n;
            for (int i = 0; i < got; i++) { float sum = 0; for (int k = 0; k < n; k++) sum += all[i * n + k]; to[i] = sum / n; }
            return got;
        }
    }
}

static class AudioDevices {
    public sealed record Mic(string Id, string Name);
    private static MMDeviceEnumerator All() => new();

    public static List<Mic> Inputs() {
        List<Mic> o = [];
        try { using var all = All(); foreach (var d in all.EnumerateAudioEndPoints(DataFlow.Capture, DeviceState.Active)) { try { o.Add(new(d.ID, d.FriendlyName)); } catch { } d.Dispose(); } } catch { }
        return o;
    }
    public static MMDevice? Input(string id) {
        using var all = All();
        if (id != "") try { var d = all.GetDevice(id); if (d.State == DeviceState.Active) return d; } catch { }
        try { return all.GetDefaultAudioEndpoint(DataFlow.Capture, Purpose.Console); } catch { return null; }
    }
    public static MMDevice? Output(string? id = null) {
        try { using var all = All(); return id != null ? all.GetDevice(id) : all.GetDefaultAudioEndpoint(DataFlow.Render, Purpose.Multimedia); } catch { return null; }
    }

    /// Headphones, earbuds or a headset.
    public static bool WearsHeadphones {
        get {
            try {
                using var o = Output();
                return o?.Properties[new PropertyKey(new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e"), 0)].Value is uint kind && kind is 3 or 5;
            } catch { return false; }
        }
    }

    /// Someone else is using a microphone.
    public static bool IsInCall {
        get {
            try {
                using var all = All();
                foreach (var d in all.EnumerateAudioEndPoints(DataFlow.Capture, DeviceState.Active)) using (d) {
                    var sessions = d.AudioSessionManager.Sessions;
                    for (int i = 0; i < sessions.Count; i++) { var s = sessions[i]; if (s.State == NAudio.CoreAudioApi.Interfaces.AudioSessionState.AudioSessionStateActive && s.GetProcessID != Environment.ProcessId && s.GetProcessID != 0) return true; }
                }
            } catch { }
            return false;
        }
    }

    /// Whether Windows lets desktop apps hear the microphone at all.
    public static bool IsAllowed {
        get {
            foreach (var where in new[] { @"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone", @"HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone", @"HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\NonPackaged" })
                if (Microsoft.Win32.Registry.GetValue(where, "Value", null) as string == "Deny") return false;
            return true;
        }
    }
}

/// Mutes the whole PC while the person talks, whatever app is in front, and puts the sound back afterwards.
static class Hush {
    private static string Note => Path.Combine(Paths.Root, "muted.txt");
    private static readonly Lock gate = new(); private static volatile string? held; private static CancellationTokenSource? waiting;
    public static bool IsOn => held != null;

    /// `after` is how long iMutter's own sound still needs.
    public static async void Begin(double after = 0) {
        waiting?.Cancel(); waiting = null;
        if (!Settings.Shared.Choices.MutesPc || held != null || Microphone.Feed != null) return;
        var mine = waiting = new();
        // Asking about every microphone takes Windows a moment, so not on the main thread.
        try { if (after > 0) await Task.Delay((int)(after * 1000), mine.Token); await Task.Run(() => Mute(mine.Token)); } catch { }
    }
    public static void End() {
        waiting?.Cancel(); waiting = null;
        lock (gate) { if (held is not string was) return; held = null; Restore(was); }
    }
    /// If iMutter closed in the middle of listening, the PC would stay silent.
    public static void Recover() { try { if (File.Exists(Note)) Restore(File.ReadAllText(Note)); } catch { } }

    private static void Mute(CancellationToken stop) {
        // With headphones the microphone doesn't hear it, so it can go on. In a call, the other person would go silent.
        if (held != null || AudioDevices.WearsHeadphones || AudioDevices.IsInCall) return;
        using var o = AudioDevices.Output();
        // The keys can be let go in the meantime, and then nothing would ever turn it on again.
        lock (gate) try { if (stop.IsCancellationRequested || held != null || o == null || o.AudioEndpointVolume.Mute) return; held = o.ID; Paths.Write(Note, o.ID); o.AudioEndpointVolume.Mute = true; } catch { }
    }
    /// The speakers it was, even if other ones are in use by now.
    private static void Restore(string id) {
        try { using var o = AudioDevices.Output(id); if (o != null) o.AudioEndpointVolume.Mute = false; Paths.Delete(Note); } catch { }
    }
}

/// The start, stop and error sounds. They're made by the Mac version's sounds/make-sounds.swift.
static class Chime {
    public enum Kind { Start, Stop, Error }
    private static readonly Dictionary<string, float[]> loaded = []; private const int rate = 48000;
    private static IWavePlayer? player; private static CancellationTokenSource? next;
    public static string PathOf(Kind kind, Sounds s) => Path.Combine(AppContext.BaseDirectory, "sounds", $"{s}-{kind}.wav".ToLowerInvariant());

    private static float[] Load(Kind kind, Sounds s, int at = rate) {
        lock (loaded) {
            var key = $"{s}{kind}{at}";
            if (loaded.TryGetValue(key, out var known)) return known;
            List<float> o = [];
            try {
                using var file = new WaveFileReader(PathOf(kind, s));
                ISampleProvider p = file.ToSampleProvider();
                if (p.WaveFormat.Channels > 1) p = p.ToMono();
                if (p.WaveFormat.SampleRate != at) p = new WdlResamplingSampleProvider(p, at);
                var part = new float[4096]; int n; while ((n = p.Read(part)) > 0) o.AddRange(part.AsSpan(0, n));
            } catch { }
            return loaded[key] = [.. o];
        }
    }

    public static void Play(Kind kind) => Play(kind, Settings.Shared.Choices.Sounds);
    public static void Play(Kind kind, Sounds s, float? volume = null) {
        if (s == Sounds.Off) return;
        float loud = volume ?? (float)Math.Pow(Settings.Shared.Choices.Volume(s), 1.7);
        if (loud <= 0) return;
        Sound([.. Load(kind, s).Select(x => x * loud)]);
    }
    private static void Sound(float[] samples) => Task.Run(() => {
        try {
            var bytes = MemoryMarshal.AsBytes<float>(samples).ToArray();
            var o = new WaveOut { BufferMilliseconds = 30, NumberOfBuffers = 3 };
            o.Init(new RawSourceWaveStream(new MemoryStream(bytes), WaveFormat.CreateIeeeFloatWaveFormat(rate, 1)));
            o.PlaybackStopped += (_, _) => { try { o.Dispose(); } catch { } };
            var old = Interlocked.Exchange(ref player, o);
            try { old?.Stop(); } catch { }
            o.Play();
        } catch { }
    });

    /// How long a sound lasts, in seconds. Zero when it won't be heard.
    public static double Length(Kind kind) { var c = Settings.Shared.Choices; return c.Sounds == Sounds.Off || c.Volume(c.Sounds) == 0 ? 0 : (double)Load(kind, c.Sounds).Length / rate + 0.1; }

    /// For a timer that's done. It's heard even when the other sounds are off.
    public static void Ring() {
        Hush.End();
        var s = Settings.Shared.Choices.Sounds == Sounds.Off ? Sounds.Marble : Settings.Shared.Choices.Sounds;
        float[] a = Load(Kind.Start, s), b = Load(Kind.Stop, s); int at = (int)(0.45 * rate);
        var both = new float[Math.Max(a.Length, at + b.Length)];
        for (int i = 0; i < a.Length; i++) both[i] += a[i] * 0.8f;
        for (int i = 0; i < b.Length; i++) both[at + i] += b[i] * 0.8f;
        Sound(both);
    }

    /// Start, a breath, then stop: what a dictation sounds like.
    public static async void Preview(Sounds s) {
        next?.Cancel(); var mine = next = new();
        Play(Kind.Start, s);
        try { await Task.Delay(800, mine.Token); Play(Kind.Stop, s); } catch { }
    }

    /// The start sound as the microphone could hear it from the speakers, or nil when there is none.
    public static float[]? Leak() { var c = Settings.Shared.Choices; return c.Sounds == Sounds.Off || c.Volume(c.Sounds) <= 0 ? null : Load(Kind.Start, c.Sounds, 16000) is { Length: > 0 } s ? s : null; }

    private static readonly Dictionary<Sounds, double[]> shapes = [];
    /// How loud the start sound is over its first 0.45 seconds, for drawing.
    public static double[] Shape(Sounds s, int bars = 30) {
        if (shapes.TryGetValue(s, out var known)) return known;
        var o = new double[bars]; var all = Load(Kind.Start, s); int step = (int)(0.45 * rate) / bars;
        for (int i = 0; i < bars; i++) for (int j = i * step; j < Math.Min((i + 1) * step, all.Length); j++) o[i] = Math.Max(o[i], Math.Abs(all[j]));
        double top = Math.Max(o.Max(), 0.001);
        return shapes[s] = o.Select(x => x / top).ToArray();
    }
}
