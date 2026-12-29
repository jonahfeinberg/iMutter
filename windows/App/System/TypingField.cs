using System.Globalization;
using Interop.UIAutomationClient;
namespace iMutter;

/// The box the person was typing in when they started talking. Only ever changes text that iMutter typed itself.
sealed class TypingField {
    public required nint Window { get; init; }
    public required uint Pid { get; init; }
    public Place Place = new();
    public string Selection = "";
    public string Typed { get; private set; } = "";
    /// Set when the person types, clicks or leaves. From then on, nothing more is typed.
    public bool IsDisturbed { get; private set; }
    /// Nil when there's no box here, or the app doesn't say.
    public IUIAutomationElement? Element { get; private set; }
    public bool IsPassword { get; private set; }
    /// The app tells what's in the box and where the cursor is.
    private bool reads; private bool isWeb;
    /// Key presses are slow one by one, and some apps drop them when there are many.
    private const int pasteAt = 24;
    /// For checks: writes nowhere, and says what it would have typed.
    public static Action<string>? Pretend;
    private static readonly HashSet<uint> woken = [];

    /// Nil when no app is in front.
    public static async Task<TypingField?> Make() {
        if (Pretend != null) return new() { Window = 1, Pid = 1 };
        var window = Native.GetForegroundWindow();
        if (window == 0) return null;
        return await Ui.Ask(() => Look(window), 1200) ?? (Ui.Look(window) is { } w ? new() { Window = w.Handle, Pid = w.Pid, Place = new() { Bundle = w.Exe, AppName = w.Name } } : null);
    }

    private static TypingField? Look(nint window) {
        if (Ui.Look(window) is not { } win) return null;
        var kind = Native.ClassOf(window);
        var made = new TypingField { Window = window, Pid = win.Pid, Place = new() { Bundle = win.Exe, AppName = win.Name }, isWeb = kind.StartsWith("Chrome_WidgetWin", StringComparison.Ordinal) || kind == "MozillaWindowClass" };
        IUIAutomationElement? e = null;
        // Browsers only start describing their pages when somebody asks, and that takes them a moment the first time.
        for (int i = 0; i < 8; i++) {
            try { e = Ui.Auto.GetFocusedElement(); } catch { }
            bool isNew; lock (woken) isNew = made.isWeb && !woken.Contains(win.Pid);
            if (!isNew || (e != null && IsBox(e, window))) break;
            Thread.Sleep(60);
        }
        lock (woken) woken.Add(win.Pid);
        if (e == null) return made;
        try { if (Native.GetForegroundWindow() != window) return null; made.IsPassword = e.CurrentIsPassword != 0; } catch { }
        if (!IsBox(e, window) && !made.Place.IsTerminal) return made;
        made.Element = e;
        if (made.IsPassword) return made;
        made.Read(e);
        return made;
    }

    /// Something that can be typed in.
    private static bool IsBox(IUIAutomationElement e, nint window) {
        try {
            int type = e.CurrentControlType;
            bool? locked = Ui.ValueOf(e) is { } v ? v.CurrentIsReadOnly != 0 : null;
            if (locked == true) return false;
            if (type is Ui.Edit) return true;
            if (type == Ui.ComboBox) return locked == false;
            if (type == Ui.Document) return !Native.ClassOf(window).StartsWith("Chrome_WidgetWin", StringComparison.Ordinal) && Native.ClassOf(window) != "MozillaWindowClass" || locked == false && Ui.Text(e, Ui.PRole) == "textbox";  // A page is a document too, but not one to type in.
            if (Ui.TextOf(e) != null && (locked == false || Ui.Text(e, Ui.PRole) == "textbox")) return true;
            // Older programs only show where their cursor blinks.
            var info = new Native.ThreadInfo { Size = System.Runtime.InteropServices.Marshal.SizeOf<Native.ThreadInfo>() };
            return Native.GetGUIThreadInfo(Native.GetWindowThreadProcessId(window, out _), ref info) && info.Caret != 0 && type is Ui.Pane or Ui.Custom or Ui.Group && info.Caret != 0;
        } catch { return false; }
    }

    private static string Plain(string s) => s.Replace("\r\n", "\n").Replace('\r', '\n').Replace('\v', '\n').Replace('\u00A0', ' ').Replace("\uFFFC", "").Replace("\u200B", "");
    private static IUIAutomationTextRange? Caret(IUIAutomationElement e) { try { var all = Ui.TextOf(e)?.GetSelection(); return all is { Length: > 0 } ? all.GetElement(0) : null; } catch { return null; } }

    private void Read(IUIAutomationElement e) {
        if (Place.IsTerminal) return;
        if (Caret(e) is { } at) try {
            Selection = Plain(at.GetText(8000));
            var whole = Ui.TextOf(e)!.DocumentRange;
            Place.Before = Before(at, 200, whole); Place.After = After(at, 200, whole); reads = true;
            var all = Plain(whole.GetText(20_000));
            // An empty box in a browser can show its hint as if it were text.
            if (isWeb && all != "" && all.Trim() == Ui.Text(e, Ui.PName).Trim() && Ui.ValueOf(e) is { } v && v.CurrentValue == "") { Place.Before = Place.After = Selection = ""; }
            Place.NearbyNames = Rules.Names(all);
            return;
        } catch { }
        // Only what's in it, and not where the cursor is. Empty is still worth knowing.
        try { if (Ui.ValueOf(e) is { } v && string.IsNullOrEmpty(v.CurrentValue)) Place.Before = Place.After = ""; } catch { }
    }
    private static string Before(IUIAutomationTextRange at, int most, IUIAutomationTextRange? whole = null) {
        var r = at.Clone();
        r.MoveEndpointByRange(TextPatternRangeEndpoint.TextPatternRangeEndpoint_End, at, TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start);
        r.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, TextUnit.TextUnit_Character, -most);
        // Browsers go on into the page around the box.
        const TextPatternRangeEndpoint start = TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start; if (whole != null && r.CompareEndpoints(start, whole, start) < 0) r.MoveEndpointByRange(start, whole, start);
        return Plain(r.GetText(most * 2));
    }
    private static string After(IUIAutomationTextRange at, int most, IUIAutomationTextRange? whole = null) {
        var r = at.Clone();
        r.MoveEndpointByRange(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, at, TextPatternRangeEndpoint.TextPatternRangeEndpoint_End);
        r.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_End, TextUnit.TextUnit_Character, most);
        const TextPatternRangeEndpoint end = TextPatternRangeEndpoint.TextPatternRangeEndpoint_End; if (whole != null && r.CompareEndpoints(end, whole, end) > 0) r.MoveEndpointByRange(end, whole, end);
        return Plain(r.GetText(most * 2));
    }

    /// The cursor is right behind this text. Apps count line breaks in different ways, so blanks don't matter.
    private Task<bool> Holds(string text) => Ui.Ask(() => {
        if (Element == null || Caret(Element) is not { } at || at.GetText(1) != "") return false;
        static string Tight(string s) => new(s.Where(c => !char.IsWhiteSpace(c)).ToArray());
        var want = Tight(text);
        return want.Length > 0 && Tight(Before(at, text.Length + 40)).EndsWith(want, StringComparison.Ordinal);
    });

    /// Carries on from text typed a moment ago, so "change Tuesday to Thursday" can reach it.
    public async Task<bool> Resume(TypingField old) {
        if (Pretend != null) { if (Typed != "" || old.Typed == "") return false; Typed = old.Typed; return true; }
        if (old.Window != Window || Typed != "" || old.Typed == "" || Selection != "" || !await IsSame(old.Element, Element)) return false;
        if (reads ? !await Holds(old.Typed) : old.IsDisturbed || old.reads) return false;
        Typed = old.Typed; Place.Before = old.Place.Before; Place.After = old.Place.After;
        return true;
    }

    public void Disturb() => IsDisturbed = true;

    private async Task<bool> IsSame(IUIAutomationElement? a, IUIAutomationElement? b) {
        if (a == null || b == null) return a == null && b == null;
        return await Ui.Ask(() => { try { if (Ui.Auto.CompareElements(a, b) != 0) return (bool?)true; } catch { } return isWeb && a.CurrentControlType == b.CurrentControlType; }) ?? true;
    }

    public bool IsAppInFront => Pretend != null || Native.GetForegroundWindow() == Window || (Ui.Front is { } f && f.Pid == Pid);
    /// Still in the same app and box.
    public async Task<bool> IsInFront() {
        if (Pretend != null) return true;
        if (Native.GetForegroundWindow() != Window) return false;
        if (Element == null) return true;
        var now = await Ui.Ask(() => Ui.Auto.GetFocusedElement());
        // No answer isn't a no.
        return now == null || await IsSame(now, Element);
    }

    /// Back where we left off, even after a click elsewhere.
    public async Task<bool> ReturnIfPossible() {
        if (!await IsInFront()) return false;
        if (IsDisturbed) { if (Typed == "" ? !reads : !reads || !await Holds(Typed)) return false; IsDisturbed = false; }
        return true;
    }

    // MARK: Writing

    private bool CanType => !IsDisturbed && Native.GetForegroundWindow() == Window;
    private static int Shared(string a, string b) { int i = 0; while (i < a.Length && i < b.Length && a[i] == b[i]) i++; while (i > 0 && ((i < a.Length && char.IsLowSurrogate(a[i])) || (i < b.Length && char.IsLowSurrogate(b[i])) || Joins(a, i) || Joins(b, i))) i--; return i; }
    private static bool Joins(string s, int i) => i < s.Length && (s[i] is '\uFE0F' or '\u200D' || s[i - 1] == '\u200D');

    /// Turns what was typed into `target`, changing as little as possible. Returns false if it had to stop.
    public async Task<bool> Write(string target) {
        if (target == Typed) return true;
        if (Pretend is { } p) { Typed = target; p(target); return true; }
        if (IsDisturbed || !await IsInFront()) return false;
        int same = Shared(Typed, target);
        // Back to the first difference, a handful of letters at a time.
        var each = StringInfo.GetTextElementEnumerator(Typed[same..]); int left = 0;
        while (each.MoveNext()) left++;
        while (left > 0) {
            if (!CanType) return false;
            int now = Math.Min(left, 12);
            Keys.Repeat(Keys.Back, now);
            for (int i = 0; i < now; i++) { var tail = Typed[same..]; int last = StringInfo.ParseCombiningCharacters(tail)[^1]; Typed = Typed[..(same + last)]; }
            left -= now;
            await Task.Delay(10);
        }
        await Type(target[Typed.Length..]);
        return Typed == target;
    }

    private static uint waiting; private static List<(uint, byte[])>? saved; private static int pastes;
    private async Task<bool> Paste(string text) {
        // Two pastes in a row: the clipboard still holds the first one, not what the person copied.
        if (saved == null || waiting != Native.GetClipboardSequenceNumber()) saved = Clip.Save();
        if (saved == null || !Clip.Write(text, true)) return false;
        waiting = Native.GetClipboardSequenceNumber(); int mine = ++pastes;
        await Task.Delay(15);
        if (!CanType) { PutBack(mine, 0); return false; }
        Keys.Press('V', Keys.Control);
        Typed += text;
        PutBack(mine, 900);
        await Task.Delay(60);
        return true;
    }
    /// The app reads the clipboard a moment later. If something else was copied meanwhile, that stays.
    private static async void PutBack(int mine, int after) {
        await Task.Delay(after);
        if (mine != pastes || saved == null) return;
        if (waiting == Native.GetClipboardSequenceNumber()) Clip.Restore(saved);
        saved = null;
    }

    private async Task Type(string text) {
        if (text == "") return;
        if (text.Length >= pasteAt && !Place.IsTerminal && CanType && await Paste(text)) return;
        // Enter sends the message in chat apps, so new lines there use Shift.
        bool plainEnter = Place.Format == Format.Rich || Place.CodeApps.Contains(Place.Bundle);
        var piece = "";
        async Task Flush() { if (piece == "") return; if (!CanType) return; Keys.Type(piece); Typed += piece; piece = ""; await Task.Delay(5); }
        var each = StringInfo.GetTextElementEnumerator(text);
        while (each.MoveNext()) {
            if (!CanType) return;
            var c = each.GetTextElement();
            if (c is "\n" or "\r\n") {
                await Flush();
                if (plainEnter) Keys.Press(Keys.Enter); else Keys.Press(Keys.Enter, Keys.Shift);
                Typed += c; await Task.Delay(10);
                continue;
            }
            if (piece.Length + c.Length > 8) await Flush();
            piece += c;
        }
        await Flush();
    }

    /// Takes the selected text's place.
    public async Task<bool> ReplaceSelection(string text) {
        if (Pretend is { } p) { Typed = text; p(text); return true; }
        if (IsDisturbed || !await IsInFront()) return false;
        if (text == "") { Keys.Press(Keys.Delete); return true; }
        await Type(text);
        return Typed == text;
    }

    /// Finds a piece of what was typed, and does something with it selected.
    private async Task<bool> With(string part, bool last, Action? act) => reads && await Holds(Typed) && await Ui.Ask(() => {
        var at = Caret(Element!); if (at == null) return false;
        var range = at.Clone(); var back = at.Clone();
        range.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, TextUnit.TextUnit_Character, -(Typed.Length + 2));
        var hit = range.FindText(part, last ? 1 : 0, 0);
        if (hit == null) return false;
        hit.Select();
        if (act == null) return true;
        Thread.Sleep(50); act(); Thread.Sleep(70);
        back.Select();
        return true;
    }, 1500);
    /// Makes pieces of what was typed bold, in apps with a Bold command.
    public async Task<bool> Bold(List<string> pieces) { bool worked = Element != null; foreach (var p in pieces) if (!await With(p, true, () => { if (CanType) Keys.Press('B', Keys.Control); })) worked = false; return worked; }
    /// Selects a blank to fill in.
    public Task Select(string part) => With(part, false, null);

    public void PressEnter() { if (Pretend is { } p) p("⏎"); else Keys.Press(Keys.Enter); }

    /// Where a piece of our text is on screen.
    public Task<List<Spot>?> Bounds(int from, int length) => Ui.Ask(() => {
        if (!reads || Element == null || Caret(Element) is not { } at) return null;
        var r = at.Clone(); int end = Typed.Length - from - length;
        r.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, TextUnit.TextUnit_Character, -(Typed.Length - from));
        if (end > 0) r.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_End, TextUnit.TextUnit_Character, -end);
        List<Spot> o = [];
        if (r.GetBoundingRectangles() is Array a) for (int i = 0; i + 3 < a.Length; i += 4) o.Add(new(Convert.ToDouble(a.GetValue(i)), Convert.ToDouble(a.GetValue(i + 1)), Convert.ToDouble(a.GetValue(i + 2)), Convert.ToDouble(a.GetValue(i + 3))));
        return o;
    });

    /// What our text looks like now, after the person may have fixed something by hand.
    public Task<string?> CurrentText() => Ui.Ask(() => {
        if (!reads || Element == null || Ui.TextOf(Element) is not { } t) return null;
        var all = Plain(t.DocumentRange.GetText(40_000));
        string before = (Place.Before ?? "").Suffix(80), after = (Place.After ?? "").Prefix(80); int from = 0;
        if (before != "") { from = all.IndexOf(before, StringComparison.Ordinal); if (from < 0 || all.IndexOf(before, from + 1, StringComparison.Ordinal) >= 0) return null; from += before.Length; }
        var rest = all[from..];
        // Leave out what was already there after the cursor.
        if (after.Trim() != "") { int at = rest.LastIndexOf(after, StringComparison.Ordinal); if (at < 0) return null; rest = rest[..at]; }
        return rest.TrimEnd('\n').Prefix(Typed.Length + 40);
    });
}

/// Reads what's around the box in the back, and gives up after a moment in apps with a lot on screen.
static class ScreenReader {
    public static async Task<Screen> Read(TypingField field) {
        if (TypingField.Pretend != null || field.Pid == Environment.ProcessId) return new();
        return await Ui.Ask(() => Look(field), 2500) ?? new();
    }

    private static Screen Look(TypingField field) {
        var o = new Screen(); List<string> pieces = [Native.TitleOf(field.Window)];
        var auto = Ui.Auto;
        if (field.Element is { } box) {
            o.Box = Screen.Kind(new[] { Ui.PName, Ui.PHelp, Ui.PId, Ui.PClass, Ui.PAbout }.Select(p => Ui.Text(box, p)).Joined(" "));
            // Up from the box, to find the page it's on.
            var walk = auto.ControlViewWalker; var at = box;
            for (int i = 0; i < 60 && at != null; i++) {
                if (at.CurrentControlType == Ui.Document && Ui.ValueOf(at)?.CurrentValue is { } url && Uri.TryCreate(url, UriKind.Absolute, out var page) && page.Scheme.StartsWith("http", StringComparison.Ordinal)) o.Site = page.Host.Low();
                try { at = walk.GetParentElement(at); } catch { break; }
            }
        }
        var cache = auto.CreateCacheRequest(); cache.AddProperty(Ui.PName);
        var shown = auto.CreateAndCondition(auto.CreatePropertyCondition(Ui.PControl, true), auto.CreatePropertyCondition(Ui.PHidden, false));
        var all = auto.ElementFromHandle(field.Window).FindAllBuildCache(TreeScope.TreeScope_Descendants, shown, cache);
        int size = 0; HashSet<string> seen = [];
        for (int i = 0; i < Math.Min(all.Length, 4000) && size < 14_000; i++) try { var s = all.GetElement(i).CachedName; if (s is { Length: > 2 } && seen.Add(s)) { s = s.Suffix(4000); pieces.Add(s); size += s.Length; } } catch { }
        o.Text = pieces.Joined("\n");
        return o;
    }
}
