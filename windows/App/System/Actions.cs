using System.Diagnostics;
using Interop.UIAutomationClient;
namespace iMutter;

public abstract record Result {
    public sealed record Done(string What) : Result;
    public sealed record Failed(string Why) : Result;
    /// Something to read, with what it's about above it.
    public sealed record Answer(string What, string Title) : Result;
}
/// Puts things back how they were. False if that isn't possible.
public delegate Task<bool> Back();

static class Shell {
    /// Shows a file in its folder.
    public static void Reveal(string file) { try { Process.Start("explorer.exe", $"/select,\"{file}\""); } catch { } }
    /// Opens a website, a file or a page in Windows' settings, the way a double-click would.
    public static bool Open(string what, string? with = null) { try { Process.Start(new ProcessStartInfo(with ?? what) { UseShellExecute = true, ArgumentList = { } , Arguments = with == null ? "" : "\"" + what.Replace("\"", "%22") + "\"" }); return true; } catch { return false; } }
}

/// Every app on this PC, from the list behind the Start menu.
static class Apps {
    public static List<AppRef> All { get; private set; } = [];
    private static DateTime looked = DateTime.MinValue;
    public static void Refresh() {
        if ((DateTime.Now - looked).TotalMinutes < 5) return;
        looked = DateTime.Now;
        var t = new Thread(() => {
            try {
                dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!;
                List<AppRef> o = [new("File Explorer", "explorer.exe")]; HashSet<string> seen = ["file explorer"];
                foreach (dynamic item in shell.NameSpace("shell:AppsFolder").Items()) {
                    string name = item.Name, path = item.Path;
                    // Their uninstallers, help pages and websites are on that list too.
                    if (Phrase.Matches(@"\b(?:uninstall|readme|help|documentation|release notes|website|manual)\b", name) || path.StartsWith("http", StringComparison.Ordinal)) continue;
                    if (seen.Add(name.Low())) o.Add(new(name, "shell:AppsFolder\\" + path));
                }
                All = o;
            } catch { }
        }) { IsBackground = true, Name = "apps" };
        t.SetApartmentState(ApartmentState.STA); t.Start();
    }

    /// An open window that belongs to this app.
    public static List<Ui.Win> WindowsOf(AppRef app) {
        var want = Phrase.Bare(app.Name); var path = app.Path.Low();
        return Ui.Windows().Where(w => app.Path == "explorer.exe" ? w.Exe == "explorer" && Native.ClassOf(w.Handle) == "CabinetWClass" : Phrase.Bare(w.Name) == want || Phrase.Bare(w.Exe) == want || (w.Exe != "" && path.EndsWith("\\" + w.Exe + ".exe", StringComparison.Ordinal)) || (w.Path != "" && w.Path.Low() == path)).ToList();
    }
}

/// Does what an order says, in the app that's in front.
static class Actions {
    /// The last sum, for "what was that plus 22".
    public static (Sum.Answer Sum, DateTime Date)? LastSum;
    /// For checks, so nothing really happens.
    public static Func<List<Order>, (Result, Back)>? Pretend;
    private static Task<bool> Yes => Task.FromResult(true); private static Task<bool> No => Task.FromResult(false);

    /// Does all of them, one after the other. Stops at the first that doesn't work.
    public static async Task<(Result, Back)> Run(List<Order> orders, TypingField field) {
        if (Pretend != null) return Pretend(orders);
        Result last = new Result.Done(""); List<Back> backs = [];
        for (int i = 0; i < orders.Count; i++) {
            if (i > 0) await Task.Delay(300);
            var order = orders[i]; var back = await Undoing(order, field);
            switch (order) {
                case Order.Remind r: (last, back) = Remind(r); break;
                case Order.Custom c: (last, back) = await Custom(c.Command, field); break;
                case Order.Timer t:
                    var item = Timers.Shared.Add(t.Label, DateTime.Now.AddSeconds(t.Seconds));
                    last = new Result.Answer(t.Label == "Alarm" ? When.Write(item.Date) : When.Write(t.Seconds), item.Title);
                    back = () => { Timers.Shared.Remove(item.Id); return Yes; };
                    break;
                case Order.StopTimer:
                    bool rang = Timers.Shared.HasRung; var gone = Timers.Shared.Stop();
                    // "Stop the timer" can be about one on the screen.
                    if (gone.Count == 0 && !rang && await Press(new() { Said = "stop timer", Ways = ["stop", "pause"], About = ["timer"] }) is Result.Done did) { last = did; back = () => No; break; }
                    last = rang ? new Result.Done("Stopped") : gone.Count == 0 ? new Result.Failed("No timer is running.") : new Result.Done(gone.Count == 1 ? "Timer canceled" : $"{gone.Count} timers canceled");
                    back = () => { Timers.Shared.PutBack(gone); return Task.FromResult(gone.Count > 0); };
                    break;
                case Order.Type t:
                    // The app that was just opened needs a moment to put the cursor somewhere.
                    TypingField? box = null;
                    for (int k = 0; k < 20; k++) { if (await TypingField.Make() is { Element: not null, IsPassword: false } made) { box = made; break; } await Task.Delay(100); }
                    if (box != null && await box.Write(Rules.Finish(t.Words, Settings.Shared.Choices, box.Place).Text)) { last = new Result.Done("Typed it"); back = () => box.Write(""); } else last = new Result.Failed("There’s nowhere to type.");
                    break;
                // "Open Notepad and search for soup" looks inside Notepad.
                case Order.Search { On: null } s when i > 0 && orders[i - 1] is Order.Open && !IsBrowserFront: last = await FindInApp(s.What); break;
                default: last = await One(order, field); break;
            }
            if (last is Result.Failed) break;
            backs.Add(back);
        }
        backs.Reverse();
        return (last, async () => { bool worked = true; for (int i = 0; i < backs.Count; i++) { if (i > 0) await Task.Delay(250); if (!await backs[i]()) worked = false; } return worked; });
    }

    private static bool IsBrowserFront => Ui.Front is { } f && Ui.IsBrowser(f.Exe);

    /// Remembers how things are now, for putting them back.
    private static async Task<Back> Undoing(Order order, TypingField field) {
        var app = Ui.Front;
        // The other way around, in the same app.
        Back With(Move m) => async () => app != null && await Ui.Bring(app.Handle) && Perform(m) is Result.Done;
        // Closes the tab that's about to open, and not one the person went to later.
        async Task<Back> ClosingNew() {
            var before = await Tabs.Current(); 
            return async () => {
                var now = await Tabs.Current();
                // It never opened, or the person is somewhere else by now.
                if (now == null || (before != null && await now.IsSame(before))) return before != null;
                await Ui.Bring(now.Window);
                return Perform(Move.CloseTab) is Result.Done;
            };
        }
        async Task<Back> ToTab() { var tab = await Tabs.Current(); return async () => tab != null && await Tabs.Show(tab); }
        switch (order) {
            // Something that was already open stays open. The app from before comes back to the front either way.
            case Order.Open o: return Apps.WindowsOf(o.App).Count > 0 ? () => Yes : async () => { foreach (var w in Apps.WindowsOf(o.App)) Native.PostMessageW(w.Handle, 0x10, 0, 0); return true; };
            case Order.Quit q: var path = q.App?.Path ?? app?.Path; return () => Task.FromResult(!string.IsNullOrEmpty(path) && Launch(path));
            case Order.TypeAnswer: return () => field.Write("");
            case Order.Click or Order.DoPress: return () => No;
            case Order.Volume: double? old = Music.Volume; bool wasMuted = Music.IsMuted; return () => { if (old == null) return No; Music.Volume = old; if (wasMuted) Music.IsMuted = true; return Yes; };
            case Order.DoMedia { Media: var m }:
                var other = m switch { Media.Pause => Media.Play, Media.Play => Media.Pause, Media.Louder => Media.Quieter, Media.Quieter => Media.Louder, Media.Mute => Media.Unmute, Media.Unmute => Media.Mute, Media.Next => Media.Last, Media.Last => Media.Next, Media.NextVideo => Media.LastVideo, Media.LastVideo => Media.NextVideo, Media.NextEpisode => Media.LastEpisode, _ => Media.NextEpisode };
                return async () => { if (m.Step() == 0) return await Music.Do(other) is not Result.Failed; return app != null && await Ui.Bring(app.Handle) && await Skip(other, field) is not Result.Failed; };
            case Order.Search or Order.Site: return await ClosingNew();
            case Order.Tab { About: Orders.NewTab }: return await ClosingNew();
            case Order.Tab or Order.TabNumber: return await ToTab();
            case Order.DoMove { Move: var move }:
                nint window = app?.Handle ?? 0;
                switch (move) {
                    case Move.NewTab or Move.ReopenTab: return IsBrowserFront ? await ClosingNew() : With(Move.CloseTab);
                    case Move.CloseTab: return With(Move.ReopenTab);
                    case Move.NextTab: return With(Move.LastTab);
                    case Move.LastTab: return With(Move.NextTab);
                    case Move.NewWindow: return async () => { var now = Native.GetForegroundWindow(); if (now == window) return true; if (Ui.Look(now)?.Exe != app?.Exe) return false; Native.PostMessageW(now, 0x10, 0, 0); return true; };
                    // Only browsers can bring a window back.
                    case Move.CloseWindow: if (!IsBrowserFront) return () => No; return async () => { var left = Ui.Windows().FirstOrDefault(w => w.Exe == app!.Exe); return left != null && await Ui.Bring(left.Handle) && Perform(Move.ReopenTab) is Result.Done; };
                    case Move.Minimize or Move.Hide: return async () => { Native.ShowWindowAsync(window, 9); return await Ui.Bring(window); };
                    case Move.Fullscreen or Move.LeaveFullscreen: bool was = Native.IsZoomed(window); return async () => { if (!await Ui.Bring(window)) return false; if (IsBrowserFront) Keys.Press(0x7A); else Native.ShowWindowAsync(window, was ? 3 : 9); return true; };
                    case Move.Back: return With(Move.Forward); case Move.Forward: return With(Move.Back); case Move.Up: return With(Move.Down); case Move.Down: return With(Move.Up);
                    case Move.Bigger: return With(Move.Smaller); case Move.Smaller: return With(Move.Bigger); case Move.Undo: return With(Move.Redo); case Move.Redo or Move.Paste: return With(Move.Undo);
                    // Typing with everything selected would replace all of it.
                    case Move.All: return async () => { if (!await Ui.Bring(window)) return false; Keys.Press(0x27); return true; };
                    case Move.Enter: return () => No;
                }
                return () => Yes;
            default: return () => Yes;
        }
    }

    private static bool Launch(string path) => path.StartsWith("shell:", StringComparison.Ordinal) ? Shell.Open(path, "explorer.exe") : Shell.Open(path);

    private static async Task<Result> One(Order order, TypingField field) {
        switch (order) {
            case Order.Open { App: var app }:
                if (Apps.WindowsOf(app).FirstOrDefault() is { } open) return await Ui.Bring(open.Handle) ? new Result.Done(app.Name) : new Result.Failed($"Couldn’t open {app.Name}.");
                Keys.Press(Hold.Dummy);
                if (!Launch(app.Path)) return new Result.Failed($"Couldn’t open {app.Name}.");
                // The next step is for this app, so it has to be in front first.
                for (int i = 0; i < 50; i++) { await Task.Delay(100); if (Apps.WindowsOf(app).FirstOrDefault() is { } w) { await Ui.Bring(w.Handle); break; } }
                return new Result.Done(app.Name);
            case Order.Quit { App: var app }:
                var all = app != null ? Apps.WindowsOf(app) : Ui.Front is { } front ? Ui.Windows().Where(w => w.Pid == front.Pid).ToList() : [];
                if (all.Count == 0) return new Result.Failed($"{app?.Name ?? "That app"} isn’t open.");
                // Asks nicely, so the app can still ask about unsaved work.
                foreach (var w in all) Native.PostMessageW(w.Handle, 0x10, 0, 0);
                return new Result.Done("Quit " + (app?.Name ?? all[0].Name));
            case Order.Site { Address: var site }:
                return Command.Address(site) is { } url && Shell.Open(url.AbsoluteUri) ? new Result.Done(site) : new Result.Failed($"Couldn’t open {site}.");
            case Order.Tab t: return await Tabs.Go(t.About);
            case Order.TabNumber n:
                if (!IsBrowserFront) return new Result.Failed("Tabs by number only work in a browser.");
                Keys.Press(n.Number == 0 ? '9' : '0' + n.Number, Keys.Control);
                return new Result.Done(n.Number == 0 ? "Last tab" : $"Tab {n.Number}");
            case Order.DoMove m: return Perform(m.Move);
            case Order.Search s: return Search(s.What, s.On);
            case Order.Math { Answer: var sum }: LastSum = (sum, DateTime.Now); return new Result.Answer(sum.Text, sum.Asked);
            case Order.TypeAnswer:
                if (LastSum is not { } l) return new Result.Failed("There’s no answer to type.");
                return await field.Write(Rules.Continuing(l.Sum.Text, Settings.Shared.Choices, field.Place).TrimEnd('.')) ? new Result.Done("Typed it") : new Result.Failed("There’s nowhere to type.");
            case Order.TimeLeft:
                if (Timers.Shared.Items.Count == 0) return new Result.Failed("No timer is running.");
                var next = Timers.Shared.Items.FirstOrDefault(i => !i.IsReminder) ?? Timers.Shared.Items[0];
                return new Result.Answer(Timers.Left(next) + " left", next.Title);
            case Order.DoMedia m: return m.Media.Step() == 0 ? await Music.Do(m.Media) : await Skip(m.Media, field);
            case Order.Volume v: Music.Volume = v.Level; return Music.Volume is double now && Math.Abs(now - v.Level) < 0.02 ? new Result.Done($"Volume {Math.Round(v.Level * 100)}%") : new Result.Failed("These speakers don’t let apps change the volume.");
            case Order.Click { Name: var name }:
                // A page that was just opened may still be loading.
                for (int i = 0; i < 4; i++) {
                    if (i > 0) await Task.Delay(500);
                    var hit = await Clicker.Find(name);
                    if (hit is { IsUnsure: true }) return new Result.Failed($"To be safe, say all of “{hit.Name.Prefix(40)}”.");
                    if (hit == null && i == 0) hit = await Clicker.Guess(name);
                    if (hit != null) return await Clicker.Click(hit) ? new Result.Done($"Clicked “{hit.Name.Prefix(40)}”") : new Result.Failed($"“{hit.Name.Prefix(40)}” didn’t react.");
                }
                return new Result.Failed($"Can’t find “{name}”.");
            case Order.Transcribe:
                if (await Tabs.Watching() is not { } video) return new Result.Failed("iMutter can’t find a video. Open it in a browser.");
                Transcriber.Shared.Show(link: video.AbsoluteUri);
                return new Result.Done("Transcribing");
            case Order.StopTranscribing:
                if (!Transcriber.Shared.IsWorking) return new Result.Failed("Nothing is being transcribed.");
                Transcriber.Shared.Stop();
                return new Result.Done("Stopped transcribing");
            case Order.DoPress p: return await Press(p.Press);
            default: return new Result.Done("");
        }
    }

    private static (Result, Back) Remind(Order.Remind r) {
        if (r.About == "" && r.At == null) return (new Result.Failed("Say what to remind you about."), () => Yes);
        if (r.At is not { } date) return (new Result.Failed("Say when, like “at 5”."), () => Yes);
        // A day without a time: in the morning, or in an hour if that's already over.
        var title = r.About == "" ? "Reminder" : r.About; var hour = DateTime.Now.AddHours(1); var moment = r.HasTime ? date : date.Date.AddHours(9) is var nine && nine > hour ? nine : hour;
        var item = Timers.Shared.Add(title, moment, true);
        return (new Result.Answer(When.Write(moment), title), () => { Timers.Shared.Remove(item.Id); return Yes; });
    }

    /// Next and previous. What the person is looking at comes first, then whatever is playing. The answer says which it was.
    private static async Task<Result> Skip(Media m, TypingField field) {
        bool back = m.Step() < 0, isEpisode = m is Media.NextEpisode or Media.LastEpisode; var page = IsBrowserFront ? await Tabs.Address(Native.GetForegroundWindow()) : null; bool isSong = page?.Host.StartsWith("music.", StringComparison.Ordinal) == true;
        // "Next song" with Spotify playing isn't about the video that's open.
        if (page != null && (m.IsWatched() || (Links.IsVideo(page) && !Music.IsInApp))) {
            var name = isSong ? "song" : isEpisode ? "episode" : "video"; var done = new Result.Done((back ? "Previous " : "Next ") + name);
            if (await Clicker.Step(back) is { } button && await Clicker.Click(button)) { Music.Moved(); return done; }
            // YouTube hides its button when there's no playlist, but the key still works.
            if (!back && page.Host.EndsWith("youtube.com", StringComparison.Ordinal) && page.AbsolutePath == "/watch" && field.Element == null) {
                Keys.Press('N', Keys.Shift);
                for (int i = 0; i < 15; i++) { await Task.Delay(120); if (await Tabs.Address(Native.GetForegroundWindow()) is { } now && now != page) { Music.Moved(); return done; } }
            }
            if (back && Links.IsVideo(page) && !Music.IsAround) { Perform(Move.Back); return new Result.Done("Went back a page"); }
            if (m.IsWatched() && !Music.IsAround) return new Result.Failed($"Can’t find a {(back ? "previous" : "next")} {name}.");
        }
        var result = await Music.Do(back ? Media.Last : Media.Next);
        return result is Result.Done ? new Result.Done((back ? "Previous " : "Next ") + (isEpisode ? "episode" : Music.IsVideo && !isSong ? "video" : "song")) : result;
    }

    private static async Task<Result> Press(Press what) {
        if (await Clicker.Find(what) is not var (hit, isDone)) return new Result.Failed("Can’t find a button for that.");
        if (what.Turns is bool on && isDone) return new Result.Done($"Already {(on ? "on" : "off")}");
        return await Clicker.Click(hit) ? new Result.Done(what.Turns is bool t ? $"Turned {(t ? "on" : "off")} “{hit.Name.Prefix(40)}”" : $"Clicked “{hit.Name.Prefix(40)}”") : new Result.Failed($"“{hit.Name.Prefix(40)}” didn’t react.");
    }

    private static Result Search(string what, string? on) {
        var browser = Ui.Front is { } f && Ui.IsBrowser(f.Exe) ? f : null;
        if (what == "") {
            // Ready for the words, which get typed into the address bar.
            if (on == null && browser != null) return Perform(Move.NewTab);
            return Shell.Open("https://" + (on == null ? "www.google.com" : Sites.Address(on) ?? "www.google.com")) ? new Result.Done(Sites.Title(on ?? "google")) : new Result.Failed("Couldn’t open a browser.");
        }
        if (Sites.Url(on ?? "google", what) is not string url) return new Result.Failed("Couldn’t search for that.");
        // In the browser that's in front, even if another one is the usual one.
        if (!(browser != null && url.StartsWith("https://", StringComparison.Ordinal) && browser.Path != "" ? Shell.Open(url, browser.Path) : Shell.Open(url))) return new Result.Failed($"Couldn’t open {Sites.Title(on ?? "google")}.");
        return new Result.Answer(what, "Searching " + Sites.Title(on ?? "google"));
    }

    /// Uses the app's own search.
    private static async Task<Result> FindInApp(string what) {
        if (Ui.Front is not { } front) return new Result.Failed("No app is open.");
        Keys.Press(front.Exe is "outlook" or "explorer" ? 'E' : 'F', Keys.Control);
        if (what == "") return new Result.Done("Search " + front.Name);
        for (int i = 0; i < 15; i++) {
            await Task.Delay(100);
            // Only ever types into something that says it's for searching.
            if (await TypingField.Make() is not { Element: { } e } box || box.Window != front.Handle) continue;
            var about = await Ui.Ask(() => new[] { Ui.PName, Ui.PHelp, Ui.PId, Ui.PClass }.Select(p => Ui.Text(e, p)).Joined(" ")) ?? "";
            if (!Phrase.Matches("search|find", about)) continue;
            return await box.Write(what) ? new Result.Answer(what, "Searching " + front.Name) : new Result.Failed($"Couldn’t search in {front.Name}.");
        }
        return new Result.Failed($"Couldn’t search in {front.Name}.");
    }

    /// Everything one of the person's own commands does.
    private static async Task<(Result, Back)> Custom(Command command, TypingField field) {
        List<Back> backs = []; List<string> problems = [];
        foreach (var step in command.Steps) {
            var what = step.What.Trim(); List<Order> orders = [];
            if (what == "") continue;
            switch (step.Kind) {
                case Command.Kind.App:
                    var app = Apps.All.FirstOrDefault(a => a.Path == what) ?? (File.Exists(what) ? new(Ui.NameOf(what), what) : null);
                    if (app == null) { problems.Add("An app from this command isn’t there any more."); continue; }
                    orders = [new Order.Open(app)]; break;
                case Command.Kind.Site:
                    if (Command.Address(what) is not { } url) { problems.Add($"“{what}” isn’t a web address."); continue; }
                    orders = [new Order.Site(url.AbsoluteUri)]; break;
                case Command.Kind.Order:
                    // Without the person's own commands, so one can't start itself.
                    if (Orders.Read(what, new() { Apps = Apps.All, IsBrowser = IsBrowserFront, JustDid = true, HasTimer = true, HasMusic = true }) is not { } found) { problems.Add($"iMutter doesn’t know “{what}”."); continue; }
                    orders = found; break;
                case Command.Kind.File:
                    if (!File.Exists(what) && !Directory.Exists(what)) { problems.Add($"“{Path.GetFileName(what)}” isn’t there any more."); continue; }
                    if (!Shell.Open(what)) problems.Add($"“{Path.GetFileName(what)}” didn’t open.");
                    continue;
            }
            var (result, back) = await Run(orders, field);
            if (result is Result.Failed f) problems.Add(f.Why); else backs.Add(back);
            await Task.Delay(200);
        }
        backs.Reverse();
        return (problems.Count == 0 ? new Result.Done(command.Say) : new Result.Failed(problems[0]), async () => { bool worked = true; foreach (var b in backs) if (!await b()) worked = false; return worked; });
    }

    private static readonly HashSet<string> tabbed = ["explorer", "notepad", "code", "cursor", "windowsterminal", "notepad++", "sublime_text", "devenv", "obsidian", "acrobat"];
    public static Result Perform(Move move) {
        if (Ui.Front is not { } front) return new Result.Failed("No app is open.");
        bool browser = Ui.IsBrowser(front.Exe), tabs = browser || tabbed.Contains(front.Exe), terminal = front.Exe == "windowsterminal"; var name = front.Name;
        Result Press(int key, params int[] around) { Keys.Press(key, around); return new Result.Done(move.Name()); }
        Result Only(bool can, string missing, int key, params int[] around) => can ? Press(key, around) : new Result.Failed($"{name} {missing}.");
        Result Show(int how) { Native.ShowWindowAsync(front.Handle, how); return new Result.Done(move.Name()); }
        const int c = Keys.Control, s = Keys.Shift;
        return move switch {
            Move.Enter => Press(Keys.Enter),
            Move.NewTab => Only(tabs, "doesn’t have tabs", front.Exe is "code" or "cursor" or "notepad++" or "sublime_text" or "devenv" ? 'N' : 'T', terminal ? [c, s] : [c]),
            Move.CloseTab => Only(tabs, "doesn’t have a tab to close", 'W', terminal ? [c, s] : [c]),
            Move.ReopenTab => Only(browser || front.Exe is "code" or "cursor" or "sublime_text", "can’t bring tabs back", 'T', c, s),
            Move.NextTab => Only(tabs, "doesn’t have tabs", 0x09, c), Move.LastTab => Only(tabs, "doesn’t have tabs", 0x09, c, s),
            Move.NewWindow => Only(tabs || front.Exe is "winword" or "excel" or "powerpnt", "can’t open a new window", 'N', front.Exe is "code" or "cursor" or "notepad" or "windowsterminal" or "sublime_text" ? [c, s] : [c]),
            Move.CloseWindow => Native.PostMessageW(front.Handle, 0x10, 0, 0) ? new Result.Done(move.Name()) : new Result.Failed("There’s no window to close."),
            Move.Minimize => Show(6), Move.Hide => HideAll(front),
            Move.Fullscreen => browser ? IsFull(front.Handle) ? new Result.Done(move.Name()) : Press(0x7A) : Show(3), Move.LeaveFullscreen => browser && IsFull(front.Handle) ? Press(0x7A) : Show(9),
            Move.Back => Press(0x25, Keys.Alt), Move.Forward => Press(0x27, Keys.Alt), Move.Reload => Only(browser || front.Exe == "explorer", "has nothing to reload", 0x74),
            Move.Up => Scroll(front, 8), Move.Down => Scroll(front, -8), Move.Top => Press(0x24, c), Move.Bottom => Press(0x23, c), Move.Bigger => Press(0xBB, c), Move.Smaller => Press(0xBD, c),
            Move.Undo => Press('Z', c), Move.Redo => Press('Y', c), Move.Copy => Press('C', c), Move.Paste => Press('V', c), Move.All => Press('A', c), _ => Press('S', c)
        };
    }
    private static Result HideAll(Ui.Win front) { foreach (var w in Ui.Windows().Where(w => w.Pid == front.Pid)) Native.ShowWindowAsync(w.Handle, 6); return new Result.Done(Move.Hide.Name()); }
    /// A window that covers its whole screen, taskbar and all.
    public static bool IsFull(nint w) {
        var info = new Native.MonitorInfo { Size = System.Runtime.InteropServices.Marshal.SizeOf<Native.MonitorInfo>() };
        return Native.GetMonitorInfoW(Native.MonitorFromWindow(w, 2), ref info) && Native.GetWindowRect(w, out var r) && r.Left <= info.All.Left && r.Top <= info.All.Top && r.Right >= info.All.Right && r.Bottom >= info.All.Bottom && !Native.IsZoomed(w);
    }

    /// The wheel only turns what's under the pointer, so that goes to the middle of the window for a moment.
    private static Result Scroll(Ui.Win front, int lines) {
        if (!Native.GetWindowRect(front.Handle, out var r) || !Native.GetCursorPos(out var old)) return new Result.Failed("There’s nothing to scroll.");
        Native.SetCursorPos((r.Left + r.Right) / 2, (r.Top + r.Bottom) / 2);
        Keys.Send(Enumerable.Range(0, Math.Abs(lines)).Select(_ => new Native.Input { Type = 0, Is = new() { Mouse = new() { Flags = 0x800, Data = unchecked((uint)(lines > 0 ? 120 : -120)), Extra = Native.Mark } } }).ToArray());
        _ = Task.Delay(120).ContinueWith(_ => Native.SetCursorPos(old.X, old.Y));
        return new Result.Done((lines > 0 ? Move.Up : Move.Down).Name());
    }
}

/// Finds a button, link or anything else that can be clicked by its name, and clicks it.
static class Clicker {
    public sealed record Target(IUIAutomationElement Element, nint Window, string Name, Role Role, Spot Frame, int Score) {
        /// Close, but it does something serious, so its whole name has to be said.
        public bool IsUnsure => Score < 50;
    }
    /// What was chosen a moment ago, so it isn't looked for twice.
    private static (string Said, nint Window, Target Target, DateTime At)? chosen;
    /// What was on the screen a moment ago, for asking about it twice.
    private static (nint Window, List<Ui.Found> All, List<Seen> Loose, DateTime At)? looked;

    private static async Task<(nint, List<Ui.Found>, List<Seen>)> Things() {
        var w = Native.GetForegroundWindow();
        if (w == 0 || Native.PidOf(w) == Environment.ProcessId) return (0, [], []);
        if (looked is { } l && l.Window == w && (DateTime.Now - l.At).TotalSeconds < 0.8) return (w, l.All, l.Loose);
        var got = await Ui.Ask(() => ((List<Ui.Found>, List<Seen>)?)Ui.Gather(w), 3500);
        if (got is not var (all, loose)) return (w, [], []);
        looked = (w, all, loose, DateTime.Now);
        return (w, all, loose);
    }
    private static Target Made(Ui.Found f, nint w, int score) => new(f.Element, w, Clicking.Label(f.Seen), f.Seen.Role, f.Seen.Frame, score);
    private static Target? Known(string said) => chosen is { } c && c.Said == said && c.Window == Native.GetForegroundWindow() && (DateTime.Now - c.At).TotalSeconds < 4 ? c.Target : null;

    /// The best match in the window that's in front. When it's close between a few, the model says which.
    public static async Task<Target?> Find(string said) {
        if (Known(said) is { } known) return known;
        var (w, all, _) = await Things();
        if (await Clicking.Decide(said, all.Select(a => a.Seen).ToList()) is not var (i, score)) return null;
        var found = Made(all[i], w, score);
        if (!found.IsUnsure) chosen = (said, w, found, DateTime.Now);
        return found;
    }
    public static async Task<Target?> Guess(string said, bool strictly = false) {
        if (Known(said) is { } known) return known;
        var (w, all, _) = await Things();
        if (await Clicking.Guess(said, all.Select(a => a.Seen).ToList(), strictly) is not int i) return null;
        var found = Made(all[i], w, 85);
        chosen = (said, w, found, DateTime.Now);
        return found;
    }
    /// The page's own button for the next video, if it shows one.
    public static async Task<Target?> Step(bool back) { var (w, all, _) = await Things(); return Clicking.Step(back, all.Select(a => a.Seen).ToList()) is int i ? Made(all[i], w, 100) : null; }
    /// The one button that does it. Nil if there's none, or if it could be more than one.
    public static async Task<(Target, bool IsDone)?> Find(Press press) {
        var (w, all, loose) = await Things();
        if (Clicking.Choose(press, all.Select(a => a.Seen).ToList(), [new([Native.TitleOf(w)], Role.None), .. loose]) is not int i) return null;
        return (Made(all[i], w, 100), press.Turns != null && all[i].Seen.IsOn == press.Turns);
    }

    public static async Task<bool> Click(Target t) {
        // The screen may be different after this.
        chosen = null; looked = null;
        // Tiles on a page often only listen to the mouse, and say it worked anyway.
        bool isTile = t.Role == Role.Row && await Ui.Ask(() => Ui.Text(t.Element, 30024) is "Chrome" or "Gecko");
        if (isTile && Mouse(await Ui.Ask(() => { try { Ui.Pattern<IUIAutomationScrollItemPattern>(t.Element, 10017)?.ScrollIntoView(); } catch { } return (Spot?)Ui.Frame(t.Element); }) ?? default, t.Window)) return true;
        // A button that doesn't answer in time has often opened something that waits for an answer itself.
        var pressed = await Ui.Ask(() => (bool?)(Ui.Press(t.Element, t.Role) ?? false), 1800);
        if (pressed != false) return true;
        // Where it is now. If it's gone, something else could be in its place.
        var frame = await Ui.Ask(() => (Spot?)Ui.Frame(t.Element)) ?? default;
        return Mouse(frame, t.Window);
    }

    /// A real click, for things that only listen to the mouse. The pointer goes back to where it was.
    private static bool Mouse(Spot f, nint window) {
        if (f.Width < 3 || f.Height < 3) return false;
        var at = new Native.Point { X = (int)f.MidX, Y = (int)f.MidY };
        // Only if that app is what's really there.
        if (Native.GetAncestor(Native.WindowFromPoint(at), 2) != window || !Native.GetCursorPos(out var old)) return false;
        Native.SetCursorPos(at.X, at.Y);
        Native.Input One(uint flags) => new() { Type = 0, Is = new() { Mouse = new() { Flags = flags, Extra = Native.Mark } } };
        // Left and right can be swapped in Windows' settings.
        bool swapped = Native.GetSystemMetrics(23) != 0;
        Keys.Send(One(swapped ? 8u : 2u), One(swapped ? 16u : 4u));
        Thread.Sleep(30);
        Native.SetCursorPos(old.X, old.Y);
        return true;
    }
}

/// Finds an open browser tab by what it's about.
static class Tabs {
    public sealed record Tab(string Title, IUIAutomationElement Element, nint Window, bool IsCurrent) {
        public Task<bool> IsSame(Tab o) => Ui.Ask(() => { try { return Ui.Auto.CompareElements(Element, o.Element) != 0; } catch { return false; } });
    }
    /// The browser in front first, then the others.
    private static List<Ui.Win> Browsers() => Ui.Windows().Where(w => Ui.IsBrowser(w.Exe)).ToList();

    private static List<Tab> In(nint window) {
        var auto = Ui.Auto; var root = auto.ElementFromHandle(window);
        // Never into the page itself, which can have tabs of its own.
        var kinds = auto.CreateCacheRequest(); kinds.AddProperty(Ui.PType); var inside = auto.CreateNotCondition(auto.CreatePropertyCondition(Ui.PType, Ui.Document));
        IUIAutomationElement? strip = null; Queue<IUIAutomationElement> next = new([root]);
        for (int seen = 0; seen < 300 && strip == null && next.TryDequeue(out var one); seen++) { var some = one.FindAllBuildCache(TreeScope.TreeScope_Children, inside, kinds); for (int i = 0; i < some.Length; i++) { var e = some.GetElement(i); if (e.CachedControlType == Ui.Tab) { strip = e; break; } next.Enqueue(e); } }
        if (strip == null) return [];
        var cache = auto.CreateCacheRequest(); cache.AddProperty(Ui.PName); cache.AddProperty(Ui.PSelected);
        var all = strip.FindAllBuildCache(TreeScope.TreeScope_Descendants, auto.CreatePropertyCondition(Ui.PType, Ui.TabItem), cache); List<Tab> o = [];
        for (int i = 0; i < Math.Min(all.Length, 400); i++) { var e = all.GetElement(i); var name = Phrase.Replace(@" [-–—] (?:Memory usage|High memory usage|Part of group|Playing audio|Audio (?:playing|muted)|Camera or microphone recording|Pinned|Sleeping|Inactive).*$", e.CachedName ?? "", _ => ""); if (name.Trim() != "") o.Add(new(name, e, window, e.GetCachedPropertyValue(Ui.PSelected) is true)); }
        return o;
    }
    private static async Task<List<Tab>> All() { List<Tab> o = []; foreach (var w in Browsers().Take(12)) o.AddRange(await Ui.Ask(() => In(w.Handle), 1500) ?? []); return o; }

    /// The one that's showing in the browser that's in front, or was last.
    public static async Task<Tab?> Current() { var w = Browsers().FirstOrDefault(); return w == null ? null : (await Ui.Ask(() => In(w.Handle)))?.FirstOrDefault(t => t.IsCurrent); }

    /// The address of the page that's showing.
    public static async Task<Uri?> Address(nint window) {
        var url = await Ui.Ask(() => {
            var auto = Ui.Auto; var page = auto.ElementFromHandle(window).FindFirst(TreeScope.TreeScope_Descendants, auto.CreateAndCondition(auto.CreatePropertyCondition(Ui.PType, Ui.Document), auto.CreatePropertyCondition(Ui.PHidden, false)));
            return page == null ? null : Ui.ValueOf(page)?.CurrentValue;
        }, 1500);
        return Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Scheme.StartsWith("http", StringComparison.Ordinal) ? u : null;
    }
    /// The video the person has open: in the browser in front, or in another one.
    public static async Task<Uri?> Watching() {
        List<(nint W, Uri Page)> pages = [];
        foreach (var w in Browsers().Take(6)) if (await Address(w.Handle) is { } page) { if (Links.IsVideo(page)) return page; pages.Add((w.Handle, page)); }
        // Another site, but it's what they're looking at.
        var front = Native.GetForegroundWindow();
        return pages.FirstOrDefault(p => p.W == front).Page;
    }

    public static async Task<bool> Show(Tab tab) {
        await Ui.Bring(tab.Window);
        return await Ui.Ask(() => Ui.Press(tab.Element, Role.Tab) == true);
    }

    public static async Task<Result> Go(string about) {
        var browsers = Browsers();
        if (browsers.Count == 0) return new Result.Failed("No browser is open.");
        var all = await All(); Tab? hit;
        if (about == Orders.NewTab) {
            var made = all.Where(t => Orders.IsNewTab(t.Title)).ToList();
            hit = made.FirstOrDefault(t => !t.IsCurrent) ?? made.FirstOrDefault();
            // There isn't one yet.
            if (hit == null) return await Ui.Bring(browsers[0].Handle) ? Actions.Perform(Move.NewTab) : new Result.Failed("Couldn’t open a new tab.");
        } else {
            if (all.Count == 0) return new Result.Failed($"iMutter can’t see the tabs in {browsers[0].Name}.");
            if (await Orders.PickTab(about, all.Select(t => t.Title).ToList()) is not int i) return new Result.Failed($"No tab about “{about}”.");
            hit = all[i];
        }
        return await Show(hit) ? new Result.Done(hit.Title) : new Result.Failed("Couldn’t switch to that tab.");
    }
}
