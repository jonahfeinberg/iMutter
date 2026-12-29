using System.Runtime.InteropServices;
using System.Text;
namespace iMutter;

/// The parts of Windows that .NET doesn't cover.
static unsafe partial class Native {
    public const nint Mark = 0x694D7574;

    [StructLayout(LayoutKind.Sequential)] public struct Point { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; public readonly int Width => Right - Left; public readonly int Height => Bottom - Top; }
    [StructLayout(LayoutKind.Sequential)] public struct KeyInput { public ushort Key, Scan; public uint Flags, Time; public nint Extra; }
    [StructLayout(LayoutKind.Sequential)] public struct MouseInput { public int X, Y; public uint Data, Flags, Time; public nint Extra; }
    [StructLayout(LayoutKind.Explicit)] public struct Either { [FieldOffset(0)] public MouseInput Mouse; [FieldOffset(0)] public KeyInput Key; }
    [StructLayout(LayoutKind.Sequential)] public struct Input { public uint Type; public Either Is; }
    [StructLayout(LayoutKind.Sequential)] public struct KeyHook { public uint Key, Scan, Flags, Time; public nint Extra; }
    [StructLayout(LayoutKind.Sequential)] public struct MouseHook { public Point At; public uint Data, Flags, Time; public nint Extra; }
    [StructLayout(LayoutKind.Sequential)] public struct Message { public nint Window; public uint Id; public nint W, L; public uint Time; public Point At; }
    [StructLayout(LayoutKind.Sequential)] public struct ThreadInfo { public int Size, Flags; public nint Active, Focus, Capture, MenuOwner, MoveSize, Caret; public Rect CaretAt; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct MonitorInfo { public int Size; public Rect All, Work; public uint Flags; }

    [DllImport("user32", SetLastError = true)] public static extern uint SendInput(uint count, Input[] inputs, int size);
    public delegate nint HookProc(int code, nint w, nint l);
    [DllImport("kernel32")] public static extern uint SetThreadExecutionState(uint what);
    public delegate void EventProc(nint hook, uint what, nint w, int obj, int child, uint thread, uint time);
    [DllImport("user32")] public static extern nint SetWinEventHook(uint from, uint to, nint module, EventProc proc, uint pid, uint thread, uint flags);
    [DllImport("user32", SetLastError = true)] public static extern nint SetWindowsHookExW(int kind, HookProc proc, nint module, uint thread);
    [DllImport("user32")] public static extern bool UnhookWindowsHookEx(nint hook);
    [DllImport("user32")] public static extern nint CallNextHookEx(nint hook, int code, nint w, nint l);
    [DllImport("user32")] public static extern int GetMessageW(out Message m, nint window, uint min, uint max);
    [DllImport("user32")] public static extern bool PostThreadMessageW(uint thread, uint id, nint w, nint l);
    [DllImport("user32")] public static extern nint SetTimer(nint window, nint id, uint ms, nint proc);
    [DllImport("kernel32")] public static extern uint GetCurrentThreadId();
    [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern nint GetModuleHandleW(string? name);
    [DllImport("user32")] public static extern short GetAsyncKeyState(int key);
    [DllImport("user32")] public static extern short GetKeyState(int key);
    [DllImport("user32")] public static extern uint MapVirtualKeyW(uint code, uint kind);
    [DllImport("user32")] public static extern int GetDoubleClickTime();

    [DllImport("user32")] public static extern nint GetForegroundWindow();
    [DllImport("user32")] public static extern bool SetForegroundWindow(nint w);
    [DllImport("user32")] public static extern bool BringWindowToTop(nint w);
    [DllImport("user32")] public static extern bool ShowWindow(nint w, int how);
    [DllImport("user32")] public static extern bool ShowWindowAsync(nint w, int how);
    [DllImport("user32")] public static extern bool IsIconic(nint w);
    [DllImport("user32")] public static extern bool IsZoomed(nint w);
    [DllImport("user32")] public static extern bool IsWindow(nint w);
    [DllImport("user32")] public static extern bool IsWindowVisible(nint w);
    [DllImport("user32")] public static extern uint GetWindowThreadProcessId(nint w, out uint pid);
    [DllImport("user32")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
    [DllImport("user32")] public static extern bool GetGUIThreadInfo(uint thread, ref ThreadInfo info);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(nint w, StringBuilder text, int max);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(nint w, StringBuilder text, int max);
    public delegate bool WindowProc(nint w, nint l);
    [DllImport("user32")] public static extern bool EnumWindows(WindowProc proc, nint l);
    [DllImport("user32")] public static extern bool EnumChildWindows(nint parent, WindowProc proc, nint l);
    [DllImport("user32")] public static extern nint GetWindow(nint w, uint which);
    [DllImport("user32")] public static extern nint GetAncestor(nint w, uint which);
    [DllImport("user32")] public static extern nint WindowFromPoint(Point p);
    [DllImport("user32")] public static extern bool GetWindowRect(nint w, out Rect r);
    [DllImport("user32")] public static extern bool GetCursorPos(out Point p);
    [DllImport("user32")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32")] public static extern int GetSystemMetrics(int which);
    [DllImport("user32")] public static extern nint MonitorFromWindow(nint w, uint flags);
    [DllImport("user32")] public static extern nint MonitorFromPoint(Point p, uint flags);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
    [DllImport("shcore")] public static extern int GetDpiForMonitor(nint monitor, int kind, out uint x, out uint y);
    [DllImport("user32")] public static extern nint GetWindowLongPtrW(nint w, int index);
    [DllImport("user32")] public static extern nint SetWindowLongPtrW(nint w, int index, nint value);
    [DllImport("user32")] public static extern bool SetWindowPos(nint w, nint after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32")] public static extern bool PostMessageW(nint w, uint id, nint wp, nint lp);
    [DllImport("dwmapi")] public static extern int DwmGetWindowAttribute(nint w, int what, out int value, int size);
    [DllImport("dwmapi")] public static extern int DwmSetWindowAttribute(nint w, int what, ref int value, int size);

    [DllImport("kernel32", SetLastError = true)] public static extern nint OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32")] public static extern bool CloseHandle(nint h);
    [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern bool QueryFullProcessImageNameW(nint p, uint flags, StringBuilder name, ref uint size);

    [StructLayout(LayoutKind.Sequential)] public struct Power { public byte Line, Flag, Percent, Saver; public int Left, Full; }
    [DllImport("kernel32")] public static extern bool GetSystemPowerStatus(out Power p);
    [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern bool CreateHardLinkW(string to, string from, nint security);

    // The clipboard, with everything on it.
    [DllImport("user32", SetLastError = true)] public static extern bool OpenClipboard(nint owner);
    [DllImport("user32")] public static extern bool CloseClipboard();
    [DllImport("user32")] public static extern bool EmptyClipboard();
    [DllImport("user32")] public static extern uint EnumClipboardFormats(uint last);
    [DllImport("user32")] public static extern nint GetClipboardData(uint format);
    [DllImport("user32")] public static extern nint SetClipboardData(uint format, nint data);
    [DllImport("user32")] public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern uint RegisterClipboardFormatW(string name);
    [DllImport("kernel32")] public static extern nint GlobalAlloc(uint flags, nuint size);
    [DllImport("kernel32")] public static extern nint GlobalLock(nint h);
    [DllImport("kernel32")] public static extern bool GlobalUnlock(nint h);
    [DllImport("kernel32")] public static extern nuint GlobalSize(nint h);
    [DllImport("kernel32")] public static extern nint GlobalFree(nint h);

    // A job closes everything in it together with this app.
    [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern nint CreateJobObjectW(nint security, string? name);
    [DllImport("kernel32")] public static extern bool SetInformationJobObject(nint job, int kind, void* info, uint size);
    [DllImport("kernel32")] public static extern bool AssignProcessToJobObject(nint job, nint process);

    public static string ClassOf(nint w) { var s = new StringBuilder(256); GetClassNameW(w, s, 256); return s.ToString(); }
    public static string TitleOf(nint w) { var s = new StringBuilder(512); GetWindowTextW(w, s, 512); return s.ToString(); }
    public static uint PidOf(nint w) { GetWindowThreadProcessId(w, out var pid); return pid; }
    public static string PathOf(uint pid) {
        var p = OpenProcess(0x1000, false, pid);
        if (p == 0) return "";
        try { var s = new StringBuilder(1024); uint n = 1024; return QueryFullProcessImageNameW(p, 0, s, ref n) ? s.ToString() : ""; } finally { CloseHandle(p); }
    }

    private static nint job;
    /// So the language model can't stay behind, even if this app crashes.
    public static void Tie(System.Diagnostics.Process p) {
        if (job == 0) {
            job = CreateJobObjectW(0, null);
            // JOBOBJECT_EXTENDED_LIMIT_INFORMATION, with only "kill on close" set.
            var info = stackalloc byte[144]; new Span<byte>(info, 144).Clear();
            *(uint*)(info + 16) = 0x2000;
            SetInformationJobObject(job, 9, info, 144);
        }
        try { AssignProcessToJobObject(job, p.Handle); } catch { }
    }
}
