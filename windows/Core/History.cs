using System.Globalization;
using System.Text.Json;
namespace iMutter;

public sealed class Dictated {
    public Guid Id { get; set; } = Guid.NewGuid();
    public DateTime Date { get; set; } = DateTime.Now;
    public string App { get; set; } = "";
    public string Raw { get; set; } = "";
    public string Text { get; set; } = "";
    public double Seconds { get; set; }
}

/// Recent dictations and the numbers on the Stats page. The words themselves are only kept as long as the person chose.
public sealed class History {
    private static History? shared;
    public static History Shared => shared ??= new();
    public sealed class Totals {
        public int Words { get; set; } public double Seconds { get; set; } public int Dictations { get; set; } public int Corrections { get; set; }
        public Dictionary<string, int> WordCounts { get; set; } = []; public Dictionary<string, int> Letters { get; set; } = []; public Dictionary<string, int> Emoji { get; set; } = [];
    }
    public List<Dictated> Recent { get; private set; } = [];
    public Totals All { get; private set; } = new();
    public event Action? Changed;
    private static string TotalsPath => Path.Combine(Paths.Root, "stats.json");
    private static readonly HashSet<string> common = [.. "the a an and or but to of in on at is it i you he she we they that this for with was are be have has had do did not my your so if as me its im just can will what there then than from up out about when get go".Split(' ')];

    private History() {
        static T? Load<T>(string path) where T : class { try { return File.Exists(path) ? JsonSerializer.Deserialize<T>(File.ReadAllText(path)) : null; } catch { return null; } }
        All = Load<Totals>(TotalsPath) ?? new();
        Recent = Load<List<Dictated>>(Paths.History) ?? [];
        // Words left over from a crash.
        try { if (File.Exists(Paths.Unfinished) && File.ReadAllText(Paths.Unfinished) is { Length: > 0 } lost) Recent.Insert(0, new() { App = "Recovered", Raw = lost, Text = lost }); } catch { }
        Paths.Delete(Paths.Unfinished);
        Tidy();
    }

    public void Add(Dictated item, int corrections) {
        Recent.Insert(0, item);
        All.Dictations++; All.Seconds += item.Seconds; All.Corrections += corrections;
        static void Count(Dictionary<string, int> d, string k) => d[k] = d.GetValueOrDefault(k) + 1;
        foreach (var bare in Phrase.Words(item.Text).Select(Phrase.Bare).Where(b => b != "")) { All.Words++; if (bare.Length > 2 && !common.Contains(bare)) Count(All.WordCounts, bare); }
        var each = StringInfo.GetTextElementEnumerator(item.Text.Low());
        while (each.MoveNext()) {
            var c = each.GetTextElement();
            if (c.Length == 1 && c[0] is >= 'a' and <= 'z') Count(All.Letters, c);
            else if (c.EndsWith('\uFE0F') || char.ConvertToUtf32(c, 0) is >= 0x1F300 and <= 0x1FAFF or 0x2705 or 0x274C or 0x2728 or 0x2B50 or 0x26A1) Count(All.Emoji, c);
        }
        if (All.WordCounts.Count > 4000) All.WordCounts = All.WordCounts.Where(w => w.Value > 1).ToDictionary();
        SaveTotals();
        Tidy();
    }

    /// Words that were taken away again. They can be copied from Recent, but don't count for the stats.
    public void Keep(string text, string app) {
        text = text.Trim();
        if (text == "" || Recent.FirstOrDefault()?.Text == text) return;
        Recent.Insert(0, new() { App = app, Raw = text, Text = text });
        Tidy();
    }

    public void Tidy() {
        var keep = Settings.Shared.Choices.History;
        double days = keep switch { iMutter.Keep.Month => 31, iMutter.Keep.Year => 366, _ => double.PositiveInfinity };
        // With history off, the last one stays in memory so it can still be copied, but is never saved.
        Recent = keep == iMutter.Keep.Off ? Recent.Take(1).ToList() : Recent.Where(r => (DateTime.Now - r.Date).TotalDays < days).Take(5000).ToList();
        if (keep == iMutter.Keep.Off) Paths.Delete(Paths.History); else Paths.Write(Paths.History, JsonSerializer.Serialize(Recent));
        Changed?.Invoke();
    }
    private void SaveTotals() => Paths.Write(TotalsPath, JsonSerializer.Serialize(All));
    public void Remove(Dictated item) { Recent.Remove(item); Tidy(); }
    public void Clear() { Recent = []; Paths.Delete(Paths.History); Changed?.Invoke(); }
    public void ClearStats() { All = new(); Paths.Delete(TotalsPath); Changed?.Invoke(); }

    /// Saves a mistake to a plain file. Nothing is ever sent.
    public void Report(Dictated item, string wanted) { try { File.AppendAllText(Paths.Mistakes, $"Date: {item.Date}\nHeard: {item.Raw}\nWrote: {item.Text}\nWanted: {wanted}\n\n"); } catch { } }
}
