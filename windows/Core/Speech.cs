using System.Numerics.Tensors;
using SherpaOnnx;
namespace iMutter;

/// Turns 16 kHz mono audio into text on this PC, one request at a time.
public sealed class SpeechEngine {
    public static readonly SpeechEngine Shared = new();
    public static readonly string[] Files = ["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"];
    public static bool IsDownloaded => Files.All(f => File.Exists(Path.Combine(Paths.Speech, f)));
    private readonly SemaphoreSlim gate = new(1, 1);
    private OfflineRecognizer? recognizer; private long lastUse = Environment.TickCount64;
    public bool IsLoaded => recognizer != null;

    public Task Load() => One(() => { Ready(); return 0; });
    private async Task<T> One<T>(Func<T> work) { await gate.WaitAsync(); try { return await Task.Run(work); } finally { lastUse = Environment.TickCount64; gate.Release(); } }

    private OfflineRecognizer Ready() {
        if (recognizer != null) return recognizer;
        if (!IsDownloaded) throw new Trouble("The speech model isn’t downloaded yet.");
        string At(string f) => Path.Combine(Paths.Speech, f);
        var c = new OfflineRecognizerConfig();
        c.FeatConfig.SampleRate = 16000; c.FeatConfig.FeatureDim = 80;
        c.ModelConfig.Transducer.Encoder = At(Files[0]); c.ModelConfig.Transducer.Decoder = At(Files[1]); c.ModelConfig.Transducer.Joiner = At(Files[2]);
        c.ModelConfig.Tokens = At(Files[3]); c.ModelConfig.ModelType = "nemo_transducer"; c.ModelConfig.Provider = "cpu"; c.ModelConfig.Debug = 0;
        c.ModelConfig.NumThreads = Math.Clamp(Environment.ProcessorCount / 2, 1, 6);
        c.DecodingMethod = "greedy_search";
        recognizer = new OfflineRecognizer(c);
        // The first run after loading is slow, so get it out of the way now.
        Read(new float[16000]);
        return recognizer;
    }

    private (string Text, string[] Tokens, float[] Times) Read(float[] samples) {
        var r = recognizer!;
        using var stream = r.CreateStream();
        stream.AcceptWaveform(16000, samples);
        r.Decode(stream);
        var got = stream.Result;
        return (got.Text.Trim(), got.Tokens ?? [], got.Timestamps ?? []);
    }

    /// Lets go of the model, so its files can be removed.
    public Task Unload() => One(() => { recognizer?.Dispose(); recognizer = null; return 0; });

    public sealed record Whole(string Text, double From, double To);
    /// The text, and where its last finished sentence ends: how many letters in, and the seconds between which nothing is said.
    public Task<(string Text, Whole? Whole)> Sentences(float[] samples) => One<(string, Whole?)>(() => {
        Ready();
        var (all, raw, times) = Read(samples);
        var tokens = raw.Select(t => t.Replace('▁', ' ')).ToArray();
        for (int at = Math.Min(tokens.Length, times.Length) - 2; at >= 0; at--) {
            if (!tokens[at].LastChar().Is(".?!") || !tokens[at + 1].StartsWith(' ') || times[at] <= 5) continue;
            var text = tokens[..(at + 1)].Joined().Trim();
            if (!all.StartsWith(text, StringComparison.Ordinal)) return (all, null);
            // The dot can be put anywhere in the pause, so it's from the last word to the next one.
            double next = times[at + 1], word = at > 0 ? times[at - 1] + 0.16 : times[at];
            return (all, new(text, Math.Min(word, next), next));
        }
        return (all, null);
    });

    /// A fan, a hum or hiss: just as loud the whole time, which talking never is. The model likes to hear "yeah" in those.
    public static bool IsSteady(float[] samples) {
        if (samples.Length is < 3200 or >= 48000) return false;
        var levels = new float[samples.Length / 320];
        for (int i = 0; i < levels.Length; i++) levels[i] = MathF.Sqrt(TensorPrimitives.SumOfSquares<float>(samples.AsSpan(i * 320, 320)));
        Array.Sort(levels);
        return levels[levels.Length / 10] > levels[levels.Length * 9 / 10] * 0.45f;
    }

    public Task<string> Transcribe(float[] samples) => One(() => {
        Ready();
        // The model needs at least a second of audio.
        var text = Read(samples.Length < 16000 ? [.. samples, .. new float[16000 - samples.Length]] : samples).Text;
        if (Phrase.Matches(LiveListener.Hums, text) && IsSteady(samples)) return "";
        if (text != "" || samples.Length >= 48000 || !samples.Any(s => Math.Abs(s) > 0.03f)) return text;
        // One quick word can get missed. With some quiet around it, it's usually heard.
        return Read([.. new float[16000], .. samples, .. new float[16000]]).Text;
    });
}

/// What the listener believes was said so far.
public sealed record Heard {
    /// Finished stretches of speech. These don't change any more.
    public string Settled = "";
    /// The stretch being spoken now. This can still change.
    public string Current = "";
    /// Seconds of quiet at the end.
    public double Quiet;
    public string Text => Settled == "" ? Current : Current == "" ? Settled : Settled + " " + Current;
}

/// Listens to growing audio and keeps re-reading the current stretch, so words show up while they are being said.
///
/// The accurate speech model is fast enough to re-read several seconds of audio a few times a second. That gives
/// better words and punctuation than a small live model would.
public sealed class LiveListener {
    private readonly Lock gate = new();
    private readonly SemaphoreSlim turn = new(1, 1);
    private readonly List<float> audio = [], all = [];
    private Heard heard = new(); private float loudest = 0.004f;
    private readonly Func<float[], Task<bool>>? keepsVoice; private readonly bool boost;
    public const int Rate = 16000; private const int frame = 320;  // 20 ms
    /// Nothing but little noises.
    public const string Hums = @"^\W*((mm+|m+-?h*m+|hm+|uh+|um+|yeah|oh)\W*)*$";
    /// The start sound, while it can still be in what the microphone hears.
    private float[]? chime; private readonly float[] sound;
    /// What it sounded like with the start sound still in it.
    private float[] original = [];
    /// The same, with everything after it too. Only until it's clear which one to go by.
    private List<float>? untouched;

    /// `early` is sound from before this started listening.
    public LiveListener(bool boost = true, float[]? chime = null, float[]? early = null, Func<float[], Task<bool>>? keepsVoice = null) {
        this.boost = boost; this.chime = chime; sound = chime ?? []; this.keepsVoice = keepsVoice;
        audio.AddRange(early ?? []); all.AddRange(early ?? []); original = chime == null ? [] : early ?? [];
    }

    /// The words so far. Little noises don't count.
    public string Text { get { lock (gate) return Phrase.Matches(Hums, heard.Text) ? "" : heard.Text; } }
    /// At least a quarter second was loud enough to be somebody talking.
    public bool HadVoice { get { float[] a = All(); return keepsVoice == null && !SpeechEngine.IsSteady(a) && Levels(a).Count(l => l > 0.02f) > 12; } }
    public void Add(float[] samples) { lock (gate) { audio.AddRange(samples); all.AddRange(samples); untouched?.AddRange(samples); } }
    public double Seconds { get { lock (gate) return (double)all.Count / Rate; } }
    public float[] All() { lock (gate) return [.. all]; }
    private float[] Audio() { lock (gate) return [.. audio]; }

    /// Takes the start sound out, with everything heard so far to go by.
    private void RemoveChime(bool isLast = false) {
        if (chime == null) return;
        var before = All(); var clean = Echo.Remove(chime, before);
        lock (gate) {
            // More can have come in while that was worked out.
            audio.Clear(); audio.AddRange(clean); audio.AddRange(all.Skip(before.Length));
            if (isLast || before.Length >= Echo.Reach(chime)) {
                original = before; untouched = clean.AsSpan().SequenceEqual(before) ? null : [.. all];
                all.Clear(); all.AddRange(audio); chime = null;
            }
        }
    }

    /// A soft first word under the start sound, like the "open" in "open Claude", can get taken out along with it. So this reads it both ways,
    /// and if there was a word in front, it stays. Needs a few words to tell, unless it's the last chance.
    private async Task KeepFirstWord(bool isLast) {
        float[] now, other;
        lock (gate) { if (untouched == null || chime != null) return; (now, other) = ([.. audio], [.. untouched]); }
        var text = await SpeechEngine.Shared.Transcribe(Prepared(now));
        if (!isLast && Phrase.Words(text).Count <= 1 && Seconds <= 3) return;
        var fuller = await SpeechEngine.Shared.Transcribe(Prepared(other));
        lock (gate) {
            // More sound can have come in while it was reading.
            if (untouched != null && HasFirstWord(fuller, text)) { audio.Clear(); audio.AddRange(untouched); all.Clear(); all.AddRange(untouched); }
            untouched = null;
        }
    }

    /// True if `fuller` is the same thing with something real in front, and not the hum the start sound turns into.
    public static bool HasFirstWord(string fuller, string text) {
        static string[] Bare(string s) => [.. Phrase.Words(s).Select(w => Phrase.Bare(w.ToString())).Where(w => w != "")];
        string[] a = Bare(fuller), b = Bare(text); int more = a.Length - b.Length;
        // "Undo" that lost its start is "do".
        if (more == 0 && a.Length > 0 && a[0] != b[0] && a[0].EndsWith(b[0], StringComparison.Ordinal) && a.Skip(1).SequenceEqual(b.Skip(1))) return true;
        if (more is <= 0 or > 4 || b.Length == 0 || Phrase.Matches(Hums, string.Join(" ", a.Take(more)))) return false;
        // The rest can be heard a little differently.
        static string Bones(string s) => new([.. Rules.Sound(s).Where(c => !"aeiou".Contains(c))]);
        int alike = a.Skip(more).Zip(b).Count(p => p.First == p.Second || Phrase.Distance(Rules.Sound(p.First), Rules.Sound(p.Second)) <= Math.Max(1, p.Second.Length / 3) || (Bones(p.First).Length > 1 && Bones(p.First) == Bones(p.Second)));
        return alike * 2 >= b.Length;
    }

    /// Reads what's new. Nil when there is nothing worth reading.
    public async Task<Heard?> Read(CancellationToken stop = default) {
        await turn.WaitAsync(stop);
        try {
            RemoveChime();
            var now = Audio(); var levels = Levels(now);
            float top = levels.Length == 0 ? 0 : levels.Max();
            if (top <= 0.0015f) return null;
            loudest = Math.Max(loudest * 0.98f, top);
            float bar = Math.Max(0.0012f, Math.Min(loudest * 0.12f, 0.02f));
            int still = 0; while (still < levels.Length && levels[^(still + 1)] < bar) still++;
            double quiet = still * 0.02;
            if (still == levels.Length) {
                // Only room noise. Keep a little lead-in and wait.
                lock (gate) {
                    if (chime == null) { if (audio.Count > Rate / 2) audio.RemoveRange(0, audio.Count - Rate / 2); untouched = null; }
                    heard = heard with { Quiet = Math.Max(heard.Quiet, quiet) };
                    return heard.Text == "" ? null : heard;
                }
            }
            // Before anything settles, this has to be decided.
            if (untouched != null) { await KeepFirstWord(quiet >= 0.8 && chime == null); now = Audio()[..now.Length]; levels = Levels(now); }
            double length = (double)now.Length / Rate;
            if (quiet >= 0.8 && length > 1 && chime == null) {
                await Settle(now.Length, stop);
                lock (gate) return heard = heard with { Quiet = quiet };
            }
            if (length > 13) {
                // Cut at the quietest moment in the recent past, so no word is split.
                int from = levels.Length / 2, to = levels.Length - 40, cut = from; float least = float.MaxValue;
                for (int i = from; i < to; i++) { float a = Around(levels, i); if (a < least) (least, cut) = (a, i); }
                await Settle(cut * frame, stop);
                now = Audio();
            }
            stop.ThrowIfCancellationRequested();
            var text = await SpeechEngine.Shared.Transcribe(Prepared(now));
            // A hum this early is most likely what's left of the start sound. If it was real, it shows a moment later.
            if (chime != null && Phrase.Matches(Hums, text)) return null;
            lock (gate) return heard = heard with { Current = text, Quiet = quiet };
        } finally { turn.Release(); }
    }

    /// The last read after the keys are let go. Short dictations are read again as a whole, which punctuates better.
    public async Task<Heard> Finish() {
        await turn.WaitAsync();
        try {
            RemoveChime(true);
            await KeepFirstWord(true);
            var live = heard.Text; int had = Phrase.Words(live).Count; bool isMine = keepsVoice == null; var now = Audio();
            Heard Keep(string settled) { lock (gate) return heard = heard with { Settled = settled, Current = "" }; }
            if (now.Length > 0 && (heard.Current != "" || Levels(now).Any(l => l > 0.0025f))) {
                if (heard.Settled != "" && isMine && Seconds < 14) {
                    var whole = await SpeechEngine.Shared.Transcribe(Prepared(All())); int count = Phrase.Words(whole).Count;
                    if (count >= Phrase.Words(heard.Settled).Count && count * 2 >= had) return Keep(whole);
                }
                await Settle(now.Length, default);
            }
            Keep(heard.Settled);
            // Words that were already on screen don't just vanish. Read it all once more, and if that finds nothing, keep them.
            if (heard.Settled == "" && isMine && !Phrase.Matches(Hums, live)) {
                var whole = await SpeechEngine.Shared.Transcribe(Prepared(All()));
                Keep(whole == "" ? live : whole);
            }
            // Most of it can't go missing either.
            if (isMine && had >= 4 && Phrase.Words(heard.Settled).Count * 2 < had) Keep(live);
            // Quick words right at the start can get taken out together with the start sound. Some of those sound like a word all by themselves.
            if (heard.Settled == "" && live == "" && isMine && original.Length is > 0 and < Rate * 5 && !Echo.IsAlone(sound, original)) {
                var first = await SpeechEngine.Shared.Transcribe(Prepared(original));
                if (!Phrase.Matches(Hums, first)) Keep(first);
            }
            return heard;
        } finally { turn.Release(); }
    }

    private async Task Settle(int count, CancellationToken stop) {
        // Letting go of the keys can cancel this. The sound stays until its words are safe, or they'd be gone for good.
        stop.ThrowIfCancellationRequested();
        float[] part; lock (gate) part = [.. audio.Take(count)];
        var text = keepsVoice == null || await keepsVoice(part) ? await SpeechEngine.Shared.Transcribe(Prepared(part)) : "";
        lock (gate) {
            audio.RemoveRange(0, Math.Min(count, audio.Count));
            heard = heard with { Current = "", Settled = text == "" ? heard.Settled : heard.Settled == "" ? text : heard.Settled + " " + text };
        }
    }

    /// Lifts quiet speech, such as whispering, to a normal level.
    private float[] Prepared(float[] samples) {
        if (!boost || samples.Length == 0) return samples;
        float peak = Math.Abs(TensorPrimitives.MaxMagnitude<float>(samples));
        if (peak is <= 0.002f or >= 0.25f) return samples;
        var o = new float[samples.Length];
        TensorPrimitives.Multiply(samples, Math.Min(0.5f / peak, 30), o);
        return o;
    }

    private static float[] Levels(float[] s) {
        var o = new float[s.Length / frame];
        for (int i = 0; i < o.Length; i++) o[i] = MathF.Sqrt(TensorPrimitives.SumOfSquares<float>(s.AsSpan(i * frame, frame)) / frame);
        return o;
    }
    private static float Around(float[] levels, int i) { float sum = 0; for (int k = Math.Max(0, i - 3); k <= Math.Min(levels.Length - 1, i + 3); k++) sum += levels[k]; return sum; }
}
