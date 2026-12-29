namespace iMutter;

/// Turns any audio or video file into text. It reads ahead while earlier parts are being understood, so long files are quick and don't fill memory.
public static class SoundFile {
    private const int rate = 16000;

    /// `parts` is the sound, 16 kHz mono, in pieces of any size. `update` gets the whole text so far and how far along it is, every time there's more.
    public static async Task<string> Transcribe(IAsyncEnumerable<float[]> parts, double length, Action<string, double> update, CancellationToken stop) {
        if (!SpeechEngine.IsDownloaded) throw new Trouble("The speech model isn’t downloaded yet. Open Settings to get it.");
        var text = ""; List<float> waiting = []; long done = 0; int since = 0;
        void Add(string words, int count) {
            waiting.RemoveRange(0, Math.Min(count, waiting.Count));
            done += count;
            if (words != "") {
                // A few sentences make a paragraph.
                if (text.LastChar().Is(".?!") && since > 420) { text += "\n\n" + words; since = 0; } else text = Phrase.Join(text, words);
                since += words.Length;
            }
            update(text, length > 0 ? Math.Min((double)done / rate / length, 1) : 0);
        }
        // Silence can make the model hear words that aren't there.
        static bool IsQuiet(float[] part) => !part.Any(s => Math.Abs(s) >= 0.002f);
        await foreach (var part in parts.WithCancellation(stop)) {
            waiting.AddRange(part);
            while (waiting.Count >= rate * 15) {
                stop.ThrowIfCancellationRequested();
                float[] now = [.. waiting.Take(rate * 15 - 1600)];
                if (IsQuiet(now)) { Add("", now.Length); continue; }
                // Up to the last whole sentence. What comes after it is read again with the rest of its own.
                if ((await SpeechEngine.Shared.Sentences(now)).Whole is { } whole) Add(whole.Text, Quietest(waiting, whole.From, Math.Max(whole.To, whole.From + 0.1)));
                else {
                    int cut = Quietest(waiting, 9, 14.9);
                    Add(await SpeechEngine.Shared.Transcribe([.. waiting.Take(cut)]), cut);
                }
            }
        }
        if (waiting.Count > 0) { float[] rest = [.. waiting]; Add(IsQuiet(rest) ? "" : await SpeechEngine.Shared.Transcribe(rest), rest.Length); }
        return text;
    }

    /// The quietest moment between two times, so words aren't split.
    private static int Quietest(List<float> s, double from, double to) {
        const int step = 160; int first = (int)(from * 100), last = Math.Min((int)(to * 100), s.Count / step), size = Math.Min(10, last - first);
        if (size <= 0) return Math.Min(Math.Max((int)(from * rate), 1), s.Count);
        var loud = new float[last - first];
        for (int i = 0; i < loud.Length; i++) for (int k = 0; k < step; k++) { var v = s[(first + i) * step + k]; loud[i] += v * v; }
        float sum = loud.Take(size).Sum(), best = sum; int at = 0;
        for (int i = size; i < loud.Length; i++) { sum += loud[i] - loud[i - size]; if (sum < best) { best = sum; at = i - size + 1; } }
        return Math.Max((first + at + size / 2) * step, 1);
    }
}
