using System.Runtime.InteropServices;
namespace iMutter;

/// Watches the whole keyboard for the talk keys, on a thread of its own so nothing iMutter does can slow down typing.
static class Keys {
    public static readonly Hold Hold = new();
    private static readonly Native.HookProc onKey = Key, onClick = Click;
    /// "Do you want to allow this app" and Ctrl+Alt+Del are on a screen of their own, where keys get let go without anyone hearing about it.
    private static readonly Native.EventProc onScreen = (_, _, _, _, _, _, _) => { lock (Hold) Hold.Forget(); Main.Post(() => { if (Dictation.Shared.IsActive) Dictation.Shared.Stop(); }); };
    private static nint keyHook, clickHook; private static uint thread; private static volatile bool watchesClicks;
    private const uint rehook = 0x8001, clicks = 0x8002, forget = 0x8003;
    public static bool IsRunning => keyHook != 0;
    /// A click landed on iMutter's own shape, which isn't leaving.
    public static Func<Native.Point, bool> IsOurs = _ => false;

    public static void Begin() {
        if (thread != 0) return;
        Connect();
        var ready = new ManualResetEventSlim();
        var t = new Thread(() => {
            thread = Native.GetCurrentThreadId();
            Hook(); ready.Set(); Native.SetWinEventHook(0x20, 0x20, 0, onScreen, 0, 0, 0);
            // Windows quietly drops a hook that was too slow once, so it's put back now and then.
            Native.SetTimer(0, 0, 20_000, 0);
            while (Native.GetMessageW(out var m, 0, 0, 0) > 0) {
                if (m.Id is 0x0113 or rehook) { bool idle; lock (Hold) idle = !Hold.IsHeld; if (idle || m.Id == rehook) Hook(); }
                if (m.Id == forget) lock (Hold) Hold.Forget();
                if (m.Id == clicks) {
                    if (watchesClicks && clickHook == 0) clickHook = Native.SetWindowsHookExW(14, onClick, Native.GetModuleHandleW(null), 0);
                    else if (!watchesClicks && clickHook != 0) { Native.UnhookWindowsHookEx(clickHook); clickHook = 0; }
                }
            }
            if (keyHook != 0) Native.UnhookWindowsHookEx(keyHook); if (clickHook != 0) Native.UnhookWindowsHookEx(clickHook);
            keyHook = clickHook = 0;
        }) { IsBackground = true, Name = "keys", Priority = ThreadPriority.Highest };
        t.Start(); ready.Wait(2000);
    }

    private static void Connect() {
        Shortcut.NameOf = NameOf;
        var d = Dictation.Shared;
        static void Post(Action a) => Main.Post(a);
        Hold.Keys = () => { var c = Settings.Shared.Choices; return (c.TalkKey, c.UsesLiteralKey ? c.LiteralKey : null); };
        Hold.IsReallyDown = k => Native.GetAsyncKeyState(k) < 0;
        Hold.OnStart = l => Post(() => d.Start(l)); Hold.OnStop = () => Post(d.Stop); Hold.OnTap = () => Post(d.Tapped); Hold.OnAbort = () => Post(d.Abort);
        Hold.OnHandsFree = () => Post(d.GoHandsFree); Hold.OnLiteral = () => Post(d.BecomeLiteral); Hold.OnDisturb = () => Post(d.Disturb);
        Hold.OnEscape = () => { if (!d.IsActive) return false; Post(() => d.Cancel()); return true; };
    }
    /// For checks, after listening in.
    public static void Rewire() { End(); Thread.Sleep(200); thread = 0; Begin(); }

    private static void Hook() {
        var old = keyHook;
        keyHook = Native.SetWindowsHookExW(13, onKey, Native.GetModuleHandleW(null), 0);
        if (old != 0) Native.UnhookWindowsHookEx(old);
    }
    public static void End() { if (thread != 0) Native.PostThreadMessageW(thread, 0x0012, 0, 0); }
    /// Clicks only matter while there's text that a click could leave behind.
    public static void WatchClicks(bool on) { if (watchesClicks == on) return; watchesClicks = on; Native.PostThreadMessageW(thread, clicks, 0, 0); }
    /// After sleep or a lock screen, where keys can be let go without anyone hearing about it.
    public static void Forget() { Native.PostThreadMessageW(thread, forget, 0, 0); }
    public static void Restart() { Forget(); Native.PostThreadMessageW(thread, rehook, 0, 0); }
    public static void Reset() { lock (Hold) Hold.Reset(); }
    /// Hands over the next key press, instead of acting on it.
    public static void Record(Action<Shortcut> done) { lock (Hold) Hold.Recorder = s => Main.Post(() => done(s)); }
    public static void StopRecording() { lock (Hold) Hold.Recorder = null; }

    private static unsafe nint Key(int code, nint w, nint l) {
        if (code == 0) {
            var k = *(Native.KeyHook*)l;
            // Other programs' made-up keys are for the app in front, not for iMutter. Checks need theirs to count.
            if (k.Extra != Native.Mark && ((k.Flags & 0x10) == 0 || CountsMadeUp)) try {
                bool down = w is 0x100 or 0x104; Hold.Verdict v;
                lock (Hold) v = Hold.Handle((int)k.Key, down, Environment.TickCount64 / 1000.0);
                if (v.Sends is { Count: > 0 } sends) Send(sends.Select(s => Make(s.Key, s.Down)).ToArray());
                if (v.Swallow) return 1;
            } catch { }
        }
        return Native.CallNextHookEx(0, code, w, l);
    }
    public static bool CountsMadeUp;

    private static unsafe nint Click(int code, nint w, nint l) {
        if (code == 0 && w is 0x201 or 0x204 or 0x207) { var m = *(Native.MouseHook*)l; if (m.Extra != Native.Mark && !IsOurs(m.At)) Main.Post(Dictation.Shared.Disturb); }
        return Native.CallNextHookEx(0, code, w, l);
    }

    // MARK: Pressing keys

    private static bool IsExtended(int k) => k is >= 0x21 and <= 0x2E or 0x5B or 0x5C or 0x5D or 0xA3 or 0xA5 or 0x6F || k is >= 0xA6 and <= 0xB7;
    private static Native.Input Make(int key, bool down) => new() { Type = 1, Is = new() { Key = new() { Key = (ushort)key, Scan = (ushort)Native.MapVirtualKeyW((uint)key, 0), Flags = (down ? 0u : 2u) | (IsExtended(key) ? 1u : 0), Extra = Native.Mark } } };
    private static Native.Input Letter(char c, bool down) => new() { Type = 1, Is = new() { Key = new() { Scan = c, Flags = 4u | (down ? 0u : 2u), Extra = Native.Mark } } };
    public static bool Send(params Native.Input[] all) => Native.SendInput((uint)all.Length, all, Marshal.SizeOf<Native.Input>()) == all.Length;

    /// A key with others held around it, like Ctrl and V.
    public static void Press(int key, params int[] around) => Send([.. around.Select(k => Make(k, true)), Make(key, true), Make(key, false), .. around.Reverse().Select(k => Make(k, false))]);
    public static void Repeat(int key, int times) => Send(Enumerable.Range(0, times).SelectMany(_ => new[] { Make(key, true), Make(key, false) }).ToArray());
    public static bool Type(string text) => Send(text.SelectMany(c => new[] { Letter(c, true), Letter(c, false) }).ToArray());
    public const int Control = 0xA2, Alt = 0xA4, Shift = 0xA0, Win = 0x5B, Enter = 0x0D, Back = 0x08, Delete = 0x2E;

    private static string? NameOf(int key) { var c = (char)(Native.MapVirtualKeyW((uint)key, 2) & 0xFFFF); return c > ' ' ? char.ToUpperInvariant(c).ToString() : null; }
}
