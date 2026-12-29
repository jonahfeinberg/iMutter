using System.Text.Json;
namespace iMutter;

/// Timers and reminders. They're saved, so they survive a restart.
sealed class Timers {
    public static readonly Timers Shared = new();
    public sealed class Item {
        public Guid Id { get; set; } = Guid.NewGuid(); public string Label { get; set; } = ""; public DateTime Date { get; set; } public bool IsReminder { get; set; }
        public string Title => IsReminder ? Label : Label == "" ? "Timer" : Label == "Alarm" ? Label : Label + " timer";
    }
    public List<Item> Items { get; private set; } = [];
    public event Action? Changed;
    private CancellationTokenSource? waiting, ringing; private DateTime? rungAt;
    public bool HasRung => rungAt is { } r && (DateTime.Now - r).TotalSeconds < 90;
    private static string Saved => Path.Combine(Paths.Root, "timers.json");

    public void Begin() { try { if (File.Exists(Saved)) Items = JsonSerializer.Deserialize<List<Item>>(File.ReadAllText(Saved)) ?? []; } catch { } Wait(); }
    public Item Add(string label, DateTime date, bool isReminder = false) { var item = new Item { Label = label, Date = date, IsReminder = isReminder }; Items = [.. Items.Append(item).OrderBy(i => i.Date)]; Save(); return item; }
    public void Remove(Guid id) { Items = Items.Where(i => i.Id != id).ToList(); Save(); }
    /// Stops the ringing, or if nothing rings, the timers that are running.
    public List<Item> Stop() {
        if (HasRung || ringing != null) { Silence(); rungAt = null; return []; }
        var gone = Items.Where(i => !i.IsReminder).ToList(); Items = Items.Where(i => i.IsReminder).ToList(); Save();
        return gone;
    }
    public void PutBack(List<Item> old) { Items = [.. Items.Concat(old).OrderBy(i => i.Date)]; Save(); }
    public void Silence() { ringing?.Cancel(); ringing = null; }
    private void Save() { if (Items.Count == 0) Paths.Delete(Saved); else Paths.Write(Saved, JsonSerializer.Serialize(Items)); Changed?.Invoke(); Wait(); }

    private async void Wait() {
        waiting?.Cancel(); var mine = waiting = new();
        try {
            while (Items.Count > 0) {
                // Looks at the clock often enough to be right after the PC wakes up.
                double left = (Items[0].Date - DateTime.Now).TotalSeconds;
                if (left > 0) { await Task.Delay((int)(Math.Min(left, 5) * 1000) + 5, mine.Token); continue; }
                // Never over someone who's talking.
                if (Dictation.Shared.IsActive || ringing != null) { await Task.Delay(300, mine.Token); continue; }
                var next = Items[0]; Items = Items.Skip(1).ToList();
                Ring(next); Save();
                return;
            }
        } catch { }
    }

    private async void Ring(Item item) {
        rungAt = DateTime.Now; bool late = (DateTime.Now - item.Date).TotalSeconds > 60;
        Dictation.Shared.Say(item.IsReminder ? item.Label : late ? $"Ended at {item.Date:h:mm tt}." : "Time’s up!", item.IsReminder ? "Reminder" : item.Title, item.IsReminder ? "Got it" : "Stop", stays: true, action: () => { Silence(); rungAt = null; });
        var mine = ringing = new();
        try { for (int i = 0; i < (item.IsReminder ? 2 : 14) && !Dictation.Shared.IsActive; i++) { Chime.Ring(); await Task.Delay(2000, mine.Token); } } catch { return; }
        if (ringing == mine) ringing = null;
    }

    public static string Left(Item i) { int s = Math.Max(0, (int)Math.Ceiling((i.Date - DateTime.Now).TotalSeconds)); return s >= 3600 ? $"{s / 3600}:{s / 60 % 60:00}:{s % 60:00}" : $"{s / 60}:{s % 60:00}"; }
}
