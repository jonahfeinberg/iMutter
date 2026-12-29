using System.Text.Json;
using SherpaOnnx;
namespace iMutter;

/// Tells the person's voice from other people's. Runs entirely on this PC.
static class Voice {
    private sealed record Profile(float[] Print, float Spread);
    public const string ModelName = "wespeaker_en_voxceleb_resnet34_LM.onnx";
    private static string Saved => Path.Combine(Paths.Root, "voice.json");
    private static readonly SemaphoreSlim turn = new(1, 1);
    private static SpeakerEmbeddingExtractor? model; private static Profile? profile; private static bool looked;
    public static string ModelPath => Path.Combine(Paths.Voice, ModelName);
    public static bool HasModel => File.Exists(ModelPath);
    private static Profile? Mine { get { if (!looked) { looked = true; try { if (File.Exists(Saved)) profile = JsonSerializer.Deserialize<Profile>(File.ReadAllText(Saved)); } catch { } } return profile; } }
    public static bool IsTaught => Mine != null;
    public static bool IsReady => HasModel && IsTaught;

    /// A "fingerprint" of whoever is speaking.
    private static float[]? Print(float[] samples) {
        if (samples.Length < 1600) return null;
        try {
            if (model == null) { var c = new SpeakerEmbeddingExtractorConfig { Model = ModelPath, NumThreads = 2, Provider = "cpu" }; model = new(c); }
            // Short clips are repeated, so there's enough to go on.
            if (samples.Length < 48000) samples = Enumerable.Range(0, 48000).Select(i => samples[i % samples.Length]).ToArray();
            using var stream = model.CreateStream();
            stream.AcceptWaveform(16000, samples); stream.InputFinished();
            if (!model.IsReady(stream)) return null;
            var raw = model.Compute(stream); float size = MathF.Sqrt(raw.Sum(x => x * x));
            return size > 0 ? raw.Select(x => x / size).ToArray() : null;
        } catch { return null; }
    }
    private static float Distance(float[] a, float[] b) { float o = 0; for (int i = 0; i < Math.Min(a.Length, b.Length); i++) o += a[i] * b[i]; return 1 - o; }
    private static async Task<T> One<T>(Func<T> what) { await turn.WaitAsync(); try { return await Task.Run(what); } finally { turn.Release(); } }

    /// Learns from several seconds of speech, cut into pieces so it knows how much this voice varies.
    public static Task<bool> Learn(float[] speech) => One(() => {
        const int piece = 32000; List<float[]> prints = [];
        for (int at = 0; at + piece <= speech.Length; at += piece) if (Print(speech[at..(at + piece)]) is { } p) prints.Add(p);
        if (prints.Count < 3) return false;
        var mean = Enumerable.Range(0, prints[0].Length).Select(i => prints.Sum(p => p[i]) / prints.Count).ToArray(); float size = MathF.Sqrt(mean.Sum(x => x * x));
        mean = mean.Select(x => x / size).ToArray();
        looked = true; profile = new(mean, prints.Max(p => Distance(p, mean)));
        Paths.Write(Saved, JsonSerializer.Serialize(profile));
        return true;
    });
    public static Task Unload() => One(() => { model?.Dispose(); model = null; return 0; });
    public static void Forget() { profile = null; looked = true; Paths.Delete(Saved); }
    /// Short clips say less about who's talking, so they get more benefit of the doubt.
    public static Task<bool> IsMe(float[] samples) => One(() => Mine is not { } p || Print(samples) is not { } other || Distance(p.Print, other) < Math.Max(0.42f, Math.Min(0.65f, p.Spread + 0.22f)) + (samples.Length < 24000 ? 0.08f : 0));
}
