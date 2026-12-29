using System.Collections.Concurrent;
using System.Diagnostics;
using Interop.UIAutomationClient;
namespace iMutter;
using Element = IUIAutomationElement;

/// Reading other apps the way a screen reader does. Always on a thread in the back, and never for long.
static class Ui {
    // What Windows calls things.
    public const int Button = 50000, CheckBox = 50002, ComboBox = 50003, Edit = 50004, Link = 50005, Image = 50006, ListItem = 50007, MenuBar = 50010, MenuItem = 50011, Radio = 50013, ScrollBar = 50014, Tab = 50018, TabItem = 50019, TextType = 50020, ToolBar = 50021, TreeItem = 50024, Custom = 50025, Group = 50026, DataItem = 50029, Document = 50030, SplitButton = 50031, Window = 50032, Pane = 50033, TitleBar = 50037;
    public const int PFrame = 30001, PPid = 30002, PType = 30003, PName = 30005, PEnabled = 30010, PId = 30011, PClass = 30012, PHelp = 30013, PControl = 30016, PPassword = 30019, PHidden = 30022, PInvokes = 30031, PToggles = 30041, PValue = 30045, PReadOnly = 30046, PSelected = 30079, PToggle = 30086, PRole = 30101, PMore = 30102, PAbout = 30159;
    private const int invoke = 10000, value = 10002, expand = 10005, select = 10010, text = 10014, toggle = 10015, scrollTo = 10017, legacy = 10018;

    private static readonly Lazy<IUIAutomation> made = new(() => {
        var a = new CUIAutomation8Class();
        // Never hang on an app that isn't answering.
        try { ((IUIAutomation2)a).ConnectionTimeout = 1500; ((IUIAutomation2)a).TransactionTimeout = 2500; } catch { }
        return (IUIAutomation)a;
    }, LazyThreadSafetyMode.ExecutionAndPublication);
    public static IUIAutomation Auto => made.Value;

    /// Asks another app something, and gives up after a while. `T` stays empty if it does.
    public static async Task<T?> Ask<T>(Func<T?> what, int longest = 900) {
        try { return await Task.Run(() => { try { return what(); } catch { return default; } }).WaitAsync(TimeSpan.FromMilliseconds(longest)); } catch { return default; }
    }

    public static T? Pattern<T>(Element e, int id) where T : class { try { return e.GetCurrentPattern(id) as T; } catch { return null; } }
    public static object? Get(Element e, int property) { try { return e.GetCurrentPropertyValue(property); } catch { return null; } }
    public static string Text(Element e, int property) => Get(e, property) as string ?? "";
    public static IUIAutomationTextPattern? TextOf(Element e) => Pattern<IUIAutomationTextPattern>(e, text);
    public static IUIAutomationValuePattern? ValueOf(Element e) => Pattern<IUIAutomationValuePattern>(e, value);

    // MARK: Windows

    public sealed record Win(nint Handle, uint Pid, string Exe, string Path, string Name, string Title);
    private static readonly ConcurrentDictionary<string, string> names = new();

    /// What people call the program: "Google Chrome", not "chrome".
    public static string NameOf(string path) => path == "" ? "" : names.GetOrAdd(path, p => {
        var file = System.IO.Path.GetFileNameWithoutExtension(p);
        if (file.Low() == "explorer") return "File Explorer";
        try { var i = FileVersionInfo.GetVersionInfo(p); foreach (var n in new[] { i.FileDescription, i.ProductName }) if (!string.IsNullOrWhiteSpace(n) && n.Length < 40) return n.Trim(); } catch { }
        return file.UpFirst();
    });

    public static Win? Look(nint w) {
        if (w == 0) return null;
        uint pid = Native.PidOf(w); var path = Native.PathOf(pid); var title = Native.TitleOf(w);
        var exe = System.IO.Path.GetFileNameWithoutExtension(path).Low(); var name = NameOf(path);
        // Apps from the Store live inside a window that belongs to Windows.
        if (exe == "applicationframehost") {
            nint inner = 0;
            Native.EnumChildWindows(w, (c, _) => { if (Native.ClassOf(c) == "Windows.UI.Core.CoreWindow" && Native.PidOf(c) != pid) { inner = c; return false; } return true; }, 0);
            if (inner != 0) { pid = Native.PidOf(inner); path = Native.PathOf(pid); exe = System.IO.Path.GetFileNameWithoutExtension(path).Low(); }
            name = title;
        }
        return new(w, pid, exe, path, name == "" ? title : name, title);
    }
    public static Win? Front => Look(Native.GetForegroundWindow());

    /// The windows people would call open, from front to back.
    public static List<Win> Windows() {
        List<Win> o = [];
        Native.EnumWindows((w, _) => {
            if (!Native.IsWindowVisible(w) || Native.GetWindow(w, 4) != 0 || Native.TitleOf(w) == "") return true;
            if ((Native.GetWindowLongPtrW(w, -20) & 0x80) != 0) return true;
            // Some are there without being shown at all.
            if (Native.DwmGetWindowAttribute(w, 14, out int hidden, 4) == 0 && hidden != 0) return true;
            if (Native.ClassOf(w) is "Progman" or "WorkerW") return true;
            if (Look(w) is { } found && found.Pid != Environment.ProcessId) o.Add(found);
            return true;
        }, 0);
        return o;
    }

    /// Puts a window in front, and waits until it is. Windows only allows that to a program that was just used, so a key nobody knows is pressed first.
    public static async Task<bool> Bring(nint w) {
        if (w == 0 || !Native.IsWindow(w)) return false;
        for (int i = 0; i < 12; i++) {
            if (Native.GetForegroundWindow() == w) return true;
            if (i % 4 == 0) {
                if (Native.IsIconic(w)) Native.ShowWindowAsync(w, 9);
                Keys.Press(Hold.Dummy);
                uint mine = Native.GetCurrentThreadId(), theirs = Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out _);
                bool tied = theirs != 0 && theirs != mine && Native.AttachThreadInput(mine, theirs, true);
                Native.BringWindowToTop(w); Native.SetForegroundWindow(w);
                if (tied) Native.AttachThreadInput(mine, theirs, false);
            }
            await Task.Delay(40);
        }
        return Native.GetForegroundWindow() == w;
    }

    public static readonly HashSet<string> Browsers = ["chrome", "msedge", "firefox", "brave", "arc", "opera", "opera_gx", "vivaldi", "zen", "dia", "chromium", "librewolf", "waterfox", "duckduckgo", "thorium", "helium", "toast"];
    public static bool IsBrowser(string exe) => Browsers.Contains(exe);

    // MARK: Everything on the screen

    public sealed record Found(Element Element, Seen Seen);
    private static readonly int[] wanted = [PType, PName, PFrame, PEnabled, PHelp, PId, PClass, PInvokes, PToggles, PToggle, PSelected, PRole, PAbout, PPassword, PReadOnly];

    /// Everything that can be clicked, and the words that aren't part of any of it.
    public static (List<Found> All, List<Seen> Loose) Gather(nint window) {
        var auto = Auto; var cache = auto.CreateCacheRequest();
        foreach (var p in wanted) cache.AddProperty(p);
        cache.TreeScope = TreeScope.TreeScope_Element;
        var root = auto.ElementFromHandle(window);
        var shown = auto.CreateAndCondition(auto.CreatePropertyCondition(PControl, true), auto.CreatePropertyCondition(PHidden, false));
        var found = root.FindAllBuildCache(TreeScope.TreeScope_Descendants, shown, cache);
        List<Found> all = []; List<(Seen Seen, bool IsHeading)> words = [];
        Native.GetWindowRect(window, out var r); var area = new Spot(r.Left, r.Top, r.Width, r.Height);
        int count = Math.Min(found.Length, 9000);
        for (int i = 0; i < count; i++) try {
            var e = found.GetElement(i);
            object? P(int p) { try { return e.GetCachedPropertyValue(p); } catch { return null; } }
            int type = P(PType) as int? ?? 0;
            if (type is ScrollBar or TitleBar or 50027 or 50038 || P(PPassword) is true) continue;
            var frame = P(PFrame) is double[] { Length: 4 } f ? new Spot(f[0], f[1], f[2], f[3]) : default;
            if (frame.Width < 3 || frame.Height < 3 || frame.Cut(area).IsEmpty) continue;
            var aria = P(PRole) as string ?? ""; var name = (P(PName) as string ?? "").Trim();
            var role = type switch {
                Button => P(PToggles) is true ? Role.Toggle : Role.Button, SplitButton => Role.MenuButton, Link => Role.Link, CheckBox => aria == "switch" ? Role.Switch : Role.Check, Radio => Role.Radio, MenuItem => Role.MenuItem, ComboBox => Role.Combo, Edit => Role.Field, TabItem => Role.Tab, ListItem or TreeItem or DataItem => Role.Row,
                Document => P(PReadOnly) is false ? Role.Area : Role.None, TextType => aria == "heading" ? Role.Heading : Role.Text, Image => Role.Image, _ => Role.None
            };
            if (role is Role.None or Role.Text or Role.Image && P(PInvokes) is true && name.Length < 200) role = Role.Button;
            if (role == Role.None) { if (type is Group or Custom && name != "" && name.Length < 200) words.Add((new([name], Role.Text, frame), aria == "heading")); continue; }
            List<string> its = [.. new[] { name, P(PAbout) as string ?? "", P(PHelp) as string ?? "" }.Select(s => s.Trim()).Where(s => s != "" && s.Length < 200).Distinct()];
            if (role is Role.Text or Role.Image or Role.Heading) { if (its.Count > 0) words.Add((new(its, role, frame), role == Role.Heading)); continue; }
            if (P(PEnabled) is false) continue;
            // A picture with no name at all often still says what it is, for whoever made it.
            if (its.Count == 0 && Clicking.Hint(P(PId) as string, P(PClass) as string) is { Length: > 0 } hint) its.Add(hint);
            bool? isOn = P(PToggles) is true ? P(PToggle) as int? == 1 : role is Role.Tab or Role.Radio ? P(PSelected) as bool? : null;
            all.Add(new(e, new(its, role, frame, isOn)));
        } catch { }
        // Words inside a button are part of it. A link in a heading is a title.
        List<Seen> loose = []; var owners = all.Where(a => a.Seen.Role != Role.Row).ToList();
        foreach (var (word, isHeading) in words) {
            Found? owner = null;
            foreach (var a in owners) { var cut = a.Seen.Frame.Cut(word.Frame); if (cut.Width * cut.Height > word.Frame.Width * word.Frame.Height * 0.85 || (isHeading && cut.Width * cut.Height > a.Seen.Frame.Width * a.Seen.Frame.Height * 0.7)) { owner = a; if (isHeading && a.Seen.Role == Role.Link) break; } }
            if (owner == null) { loose.Add(word); continue; }
            foreach (var n in word.Names) if (owner.Seen.Names.Count < 12 && !owner.Seen.Names.Contains(n)) owner.Seen.Names.Add(n);
            if (isHeading) { int at = all.IndexOf(owner); if (at >= 0) all[at] = owner with { Seen = owner.Seen with { IsTitle = true } }; }
        }
        return (all, loose);
    }

    /// Presses it the way a screen reader would. Nil when that isn't possible.
    public static bool? Press(Element e, Role role) {
        try { Pattern<IUIAutomationScrollItemPattern>(e, scrollTo)?.ScrollIntoView(); } catch { }
        if (Clicking.IsField(role)) { try { e.SetFocus(); return true; } catch { return null; } }
        try {
            if (role is not (Role.Tab or Role.Radio) && Pattern<IUIAutomationInvokePattern>(e, invoke) is { } a) { a.Invoke(); return true; }
            if (Pattern<IUIAutomationTogglePattern>(e, toggle) is { } b) { b.Toggle(); return true; }
            if (Pattern<IUIAutomationSelectionItemPattern>(e, select) is { } c) { c.Select(); return true; }
            if (Pattern<IUIAutomationExpandCollapsePattern>(e, expand) is { } d) { if (d.CurrentExpandCollapseState == ExpandCollapseState.ExpandCollapseState_Expanded) d.Collapse(); else d.Expand(); return true; }
            if (Pattern<IUIAutomationLegacyIAccessiblePattern>(e, legacy) is { } l && l.CurrentDefaultAction is { Length: > 0 }) { l.DoDefaultAction(); return true; }
        } catch (System.Runtime.InteropServices.COMException x) when ((uint)x.HResult is 0x80131505 or 0x80040201) {
            // Some buttons open something and don't answer until it closes. A second click would undo the first.
            return (uint)x.HResult == 0x80131505 ? true : null;
        } catch { }
        return null;
    }
    public static Spot Frame(Element e) { try { var r = e.CurrentBoundingRectangle; return new(r.left, r.top, r.right - r.left, r.bottom - r.top); } catch { return default; } }
}
