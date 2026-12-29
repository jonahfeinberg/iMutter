using System.Numerics.Tensors;
namespace iMutter;

/// Takes iMutter's own start sound back out of a recording. The microphone hears it from the speakers,
/// and the speech model writes that little hum down as "mm-hmm".
///
/// The sound is known exactly, so this works out how the room changed it, subtracts that, and silences
/// whatever is left until the person really starts to talk.
public static class Echo {
    private const int frame = 320, taps = 800;
    /// How far apart the sound and the recording can start.
    private const int early = 6400, late = 6400;
    /// Room sound keeps going a little after the sound ends.
    private const int tail = 4800;

    /// How much of a recording can still have the sound in it.
    public static int Reach(float[] sound) => sound.Length + late + tail;

    /// `heard` starts at the start of the recording.
    public static float[] Remove(float[] sound, float[] heard) {
        int count = Math.Min(heard.Length, Reach(sound));
        if (count <= frame * 4 || sound.Length <= taps || Place(sound, heard.AsSpan(0, count)) is not (int at, > 0.3f)) return heard;
        // The sound as it would have been recorded: moved into place, with whatever played before the microphone was on cut off.
        int from = at - taps / 4;
        var clean = new float[count];
        for (int i = 0; i < sound.Length; i++) if (i + from >= 0 && i + from < count) clean[i + from] = sound[i];
        var echo = Shaped(clean, heard.AsSpan(0, count));
        var left = (float[])heard.Clone();
        for (int i = 0; i < count; i++) left[i] -= echo[i];
        // Talking starts where clearly more is left over than a trace of the sound.
        float[] a = Levels(echo), b = Levels(left.AsSpan(0, count));
        float trace = 0; int run = 0, start = -1;
        for (int i = 0; i < b.Length; i++) {
            trace = Math.Max(a[i], trace * 0.93f);
            run = b[i] > Math.Max(trace * 0.8f, 0.0015f) ? run + 1 : 0;
            if (run == 4) { start = i - 3; break; }
        }
        Array.Clear(left, 0, start >= 0 ? Math.Max(0, start - 5) * frame : count);
        return left;
    }

    /// True if there's nothing in a recording but the sound.
    public static bool IsAlone(float[] sound, float[] heard) {
        int count = Math.Min(heard.Length, Reach(sound));
        if (count <= frame * 4 || sound.Length <= taps || Place(sound, heard.AsSpan(0, count)) is not (int at, > 0.3f)) return false;
        int from = at - taps / 4;
        var clean = new float[count];
        for (int i = 0; i < sound.Length; i++) if (i + from >= 0 && i + from < count) clean[i + from] = sound[i];
        var echo = Shaped(clean, heard.AsSpan(0, count)); var left = (float[])heard.Clone();
        for (int i = 0; i < count; i++) left[i] -= echo[i];
        // The very start still has echoes from before the microphone was on.
        return Levels(left).Skip(3).DefaultIfEmpty(0).Max() < Math.Max(0.004f, Levels(heard.AsSpan(0, count)).DefaultIfEmpty(0).Max() * 0.15f);
    }

    /// Where the sound begins in the recording (before zero if it began first), and how alike they are there.
    private static (int, float)? Place(float[] sound, ReadOnlySpan<float> heard) {
        (int At, float Alike)? best = null;
        void Look(int at, ReadOnlySpan<float> h) {
            int skip = Math.Max(0, -at), begin = Math.Max(0, at), n = Math.Min(sound.Length - skip, h.Length - begin);
            if (n <= frame * 4) return;
            var x = sound.AsSpan(skip, n); var y = h.Slice(begin, n);
            float power = MathF.Sqrt(TensorPrimitives.SumOfSquares<float>(x) * TensorPrimitives.SumOfSquares(y));
            if (power <= 0) return;
            // Loud parts of the sound say more than its fading end.
            float alike = Math.Abs(TensorPrimitives.Dot(x, y)) / power;
            if (alike > (best?.Alike ?? 0)) best = (at, alike);
        }
        for (int at = -early; at <= late; at += 4) Look(at, heard);
        if (best is { } rough) for (int at = rough.At - 4; at <= rough.At + 4; at++) Look(at, heard);
        return best;
    }

    /// The filter that makes `x` most like `y`, applied to `x`. It stands for the speakers, the room and the microphone.
    private static float[] Shaped(float[] x, ReadOnlySpan<float> y) {
        int n = x.Length;
        float[] padded = new float[n + taps], target = new float[n + taps];
        x.CopyTo(padded, 0); y.CopyTo(target);
        double[] auto = new double[taps], cross = new double[taps];
        for (int k = 0; k < taps; k++) { auto[k] = TensorPrimitives.Dot<float>(x, padded.AsSpan(k, n)); cross[k] = TensorPrimitives.Dot<float>(x, target.AsSpan(k, n)); }
        var made = new float[n];
        if (auto[0] <= 0) return made;
        auto[0] *= 1.001;
        var filter = Solve(auto, cross);
        // Convolve: each tap adds a later, quieter copy.
        for (int k = 0; k < taps && k < n; k++) TensorPrimitives.MultiplyAdd(x.AsSpan(0, n - k), (float)filter[k], made.AsSpan(k), made.AsSpan(k));
        return made;
    }

    /// Levinson's way of solving a symmetric Toeplitz system.
    private static double[] Solve(double[] r, double[] y) {
        int count = r.Length;
        double[] f = new double[count], next = new double[count], x = new double[count];
        f[0] = 1; x[0] = y[0] / r[0]; double error = r[0];
        for (int n = 1; n < count; n++) {
            double miss = 0, shy = 0;
            for (int i = 0; i < n; i++) { miss += f[i] * r[n - i]; shy += x[i] * r[n - i]; }
            double k = -miss / error;
            for (int i = 0; i <= n; i++) next[i] = (i < n ? f[i] : 0) + k * (i == 0 ? 0 : f[n - i]);
            (f, next) = (next, f);
            error *= 1 - k * k;
            if (!(error > 0)) return x;
            double g = (y[n] - shy) / error;
            for (int i = 0; i <= n; i++) x[i] += g * f[n - i];
        }
        return x;
    }

    private static float[] Levels(ReadOnlySpan<float> s) {
        var o = new float[Math.Max(0, s.Length / frame)];
        for (int i = 0; i < o.Length; i++) o[i] = MathF.Sqrt(TensorPrimitives.SumOfSquares(s.Slice(i * frame, frame)) / frame);
        return o;
    }
}
