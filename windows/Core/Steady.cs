namespace iMutter;

/// Stops live words from flickering. The speech model re-reads the same sound several times and changes its mind
/// about punctuation and the newest word. A change only shows once two readings in a row agree on it.
public sealed class Steady {
    public List<string> Shown { get; private set; } = [];
    private List<string> last = [];

    public string Take(Heard heard) {
        var now = Phrase.Words(heard.Text);
        // The stretch is over and read as a whole, which is as sure as it gets.
        if (heard.Current == "" && heard.Quiet >= 0.8 && now.Count > 0) { Shown = [.. now]; last = now; return heard.Text; }
        // The newest word is often half-heard, so it waits for the next reading unless the speaker paused.
        if (heard.Quiet < 0.2 && heard.Current != "" && now.Count > 0) now.RemoveAt(now.Count - 1);
        if (heard.Quiet < 0.5 && heard.Current != "" && now.Count > 0 && now[^1].LastChar().Is(".,!?")) now[^1] = now[^1].DropLast();
        int same = 0;
        while (same < Math.Min(Shown.Count, now.Count) && Phrase.Bare(Shown[same]) == Phrase.Bare(now[same])) same++;
        if (same == Shown.Count) {
            // Only new words, plus punctuation that has now settled on the word before them.
            if (same > 0 && now.Count > same && last.Count >= same && last[same - 1] == now[same - 1]) Shown[same - 1] = now[same - 1];
            Shown.AddRange(now.Skip(same));
        } else if (now.Count >= same && last.Count > same && now.Count > same && Phrase.Bare(last[same]) == Phrase.Bare(now[same])) {
            Shown = [.. Shown.Take(same), .. now.Skip(same)];
        }
        last = now;
        return Shown.Joined(" ");
    }
}
