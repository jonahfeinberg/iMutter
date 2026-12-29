using System.Globalization;
using System.Text.RegularExpressions;
namespace iMutter;

/// Times said out loud: "20 minutes", "tomorrow at 9", "Friday morning".
public static class When {
    private const string unit = "(hours?|hrs?|minutes?|mins?|seconds?|secs?)";
    private const string amount = @"(\d+(?:\.\d+)?|an?|half an?|a half|a couple(?: of)?|a few)";
    private const string stretch = "(?:" + amount + "[ -]" + unit + @"(?: and a (half|quarter))?|(\d+) and a (half|quarter) " + unit + ")";
    public const string Length = stretch + "(?:,? (?:and )?" + stretch + ")*";

    /// "An hour and a half" in seconds.
    public static double? Seconds(string said) {
        var s = Sum.Digits(said.Low()).TrimPunctSpace();
        if (!Text.Rx("^" + Length + "$", false).IsMatch(s)) return null;
        double total = 0;
        foreach (Match m in Text.Rx(stretch, false).Matches(s)) {
            var p = m.Parts(); bool isLate = p[4] != "";
            string u = isLate ? p[6] : p[2], extra = isLate ? p[5] : p[3], n = isLate ? p[4] : p[1];
            double size = u.StartsWith('h') ? 3600 : u.StartsWith('m') ? 60 : 1;
            double count = double.TryParse(n, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : n.Contains("half") ? 0.5 : n.Contains("couple") ? 2 : n.Contains("few") ? 3 : 1;
            total += (count + (extra == "half" ? 0.5 : extra == "quarter" ? 0.25 : 0)) * size;
        }
        return total > 0 && total <= 366 * 86400.0 ? total : null;
    }

    public static string Write(double seconds) {
        long s = (long)Math.Round(seconds, MidpointRounding.AwayFromZero);
        var parts = new[] { (s / 3600, "hour"), (s / 60 % 60, "minute"), (s % 60, "second") }.Where(p => p.Item1 > 0).Select(p => $"{p.Item1} {p.Item2}{(p.Item1 == 1 ? "" : "s")}").ToList();
        return parts.Count == 0 ? "0 seconds" : parts.Joined(" ");
    }

    private static readonly string[] months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"];
    private const string clock = @"(?:(?:at|by|for|around) )?(?:(\d{1,2})(?::(\d{2})| (\d{2}))? ?(a\.?m\.?|p\.?m\.?|o['’]clock)(?![a-z])|(?:at|by) (\d{1,2})(?::(\d{2})| (\d{2}))?(?! ?(?:\d|%|people|percent|dollars|minutes|hours|of\b))|(\d{1,2}):(\d{2})|(noon|midnight))";
    private const string part = "(?:(?:in the|this|at) )?(morning|afternoon|evening|night)";
    private const string day = "(?:(?:on|by|for|this|next|this coming) )?(today|tonight|tomorrow|tomorrow night|the day after tomorrow|(?:sun|mon|tues|wednes|thurs|fri|satur)day)";
    private const string date = @"(?:(?:on|by|for) )?(?:(january|february|march|april|may|june|july|august|september|october|november|december) (\d{1,2})(?:st|nd|rd|th)?|the (\d{1,2})(?:st|nd|rd|th))";

    public sealed record Found(DateTime Date, bool HasTime, string Rest);

    /// The moment in what was said, and the words that are left without it. Without a time of day, `hasTime` is false.
    public static Found? Find(string said, DateTime? at = null) {
        var now = at ?? DateTime.Now; var rest = Sum.Digits(said);
        string[]? Take(string pattern) {
            var all = Text.Rx(@"(?<![\w$])(?:" + pattern + @")(?!\w)").Matches(rest);
            if (all.Count == 0) return null;
            var m = all[^1];
            rest = rest.Remove(m.Index, m.Length);
            return m.Parts().Select(p => p.Low()).ToArray();
        }
        Found Done(DateTime d, bool hasTime) => new(d, hasTime, Phrase.Replace(@"\s+", rest, _ => " ").Trim(' ', '\t', ',', '.'));

        if (Take("(?:in|after) (" + Length + ")(?: from now)?|(" + Length + ") from now") is { } gap) {
            var s = Seconds(gap[1] == "" ? gap.FirstOrDefault(g => g.EndsWith("from now", StringComparison.Ordinal))?.DropLast(9) ?? "" : gap[1]);
            return s is double n ? Done(now.AddSeconds(n), true) : null;
        }
        if (Take(@"in (\d+|an?) (days?|weeks?|months?)(?: from now)?") is { } ahead) {
            int n = int.TryParse(ahead[1], out var k) ? k : 1;
            if (n >= 1000) return null;
            var to = ahead[2].StartsWith('d') ? now.AddDays(n) : ahead[2].StartsWith('w') ? now.AddDays(7 * n) : now.AddMonths(n);
            var h = Take(clock) is { } c ? Hour(c, "") : null;
            return Done(h is { } hm ? to.Date.AddHours(hm.H).AddMinutes(hm.M) : to.Date, h != null);
        }

        var start = now.Date;
        // Which day.
        DateTime? on = null; var half = "";
        if (Take(date) is { } named) {
            int month = named[1] == "" ? 0 : Array.IndexOf(months, named[1]) + 1;
            if (!int.TryParse(month > 0 ? named[2] : named[3], out var d) || d is < 1 or > 31) return null;
            for (var x = start; x < start.AddYears(9); x = x.AddDays(1)) if (x.Day == d && (month == 0 || x.Month == month)) { on = x; break; }
        } else if (Take(day) is { } spoken) {
            switch (spoken[1]) {
                case "today": on = start; break;
                case "tonight": on = start; half = "night"; break;
                case "tomorrow": on = start.AddDays(1); break;
                case "tomorrow night": on = start.AddDays(1); half = "night"; break;
                case "the day after tomorrow": on = start.AddDays(2); break;
                // On a Friday, "Friday" is the next one.
                default: var x = start.AddDays(1); while (!x.DayOfWeek.ToString().Equals(spoken[1], StringComparison.OrdinalIgnoreCase)) x = x.AddDays(1); on = x; break;
            }
        }
        var time = Take(clock);
        if (Take(part) is { } p2) half = p2[1];
        if (time != null) {
            if (Hour(time, half) is not { } hm) return null;
            var (h, m) = hm;
            bool isExact = (time[4] != "" && !time[4].StartsWith('o')) || time[10] != "" || half != "" || h > 12 || h == 0;
            if (on is { } b) {
                // "Tomorrow at 9" is in the morning, and "Friday at 5" is not.
                var moment = b.AddHours(isExact || h > 6 ? h : (h + 12) % 24).AddMinutes(m);
                // "Today at 9", said at noon.
                return !isExact && moment <= now && h < 12 ? Done(moment.AddHours(12), true) : Done(moment, true);
            }
            // The next time the clock says that.
            List<DateTime> options = [start.AddHours(h).AddMinutes(m)];
            if (!isExact) options.Add(options[0].AddHours(h == 12 ? -12 : 12));
            options.AddRange(options.Select(o => o.AddDays(1)).ToList());
            var later = options.Where(o => o > now).Order().ToList();
            if (later.Count == 0) return null;
            // Nobody means 3 in the morning.
            return Done(isExact ? later[0] : later.Where(o => o.Hour is >= 6 and <= 23).Cast<DateTime?>().FirstOrDefault() ?? later[0], true);
        }
        if (half != "") {
            int h = half switch { "afternoon" => 15, "evening" => 18, "night" => 20, _ => 9 };
            var moment = (on ?? start).AddHours(h);
            if (on == null && moment <= now) moment = moment.AddDays(1);
            return moment <= now ? Done(now.AddHours(1), true) : Done(moment, true);
        }
        return on is { } plain ? Done(plain, false) : null;
    }

    /// Hour and minute from what `clock` found.
    private static (int H, int M)? Hour(string[] p, string half) {
        if (p[10] == "noon") return (12, 0);
        if (p[10] == "midnight") return (0, 0);
        if (!int.TryParse(p[1] == "" ? p[5] == "" ? p[8] : p[5] : p[1], out var h)) return null;
        int m = int.TryParse(new[] { p[2], p[3], p[6], p[7], p[9] }.FirstOrDefault(s => s != ""), out var k) ? k : 0;
        if (h >= 24 || m >= 60) return null;
        bool isLate = p[4].StartsWith('p') || (!p[4].StartsWith('a') && half is "afternoon" or "evening" or "night"), isEarly = p[4].StartsWith('a') || half == "morning";
        if (isLate && h < 12) h += 12;
        if (isEarly && h == 12) h = 0;
        return (h, m);
    }

    /// "Today at 5:00 PM", "Friday at 9:00 AM", "January 5".
    public static string Write(DateTime d, bool hasTime = true, DateTime? at = null) {
        var c = CultureInfo.InvariantCulture; int gap = (d.Date - (at ?? DateTime.Now).Date).Days;
        var name = gap == 0 ? "Today" : gap == 1 ? "Tomorrow" : gap > 1 && gap < 7 ? d.ToString("dddd", c) : d.ToString("MMMM d", c);
        return hasTime ? $"{name} at {d.ToString("h:mm tt", c)}" : name;
    }
}
