using System.Diagnostics;
using System.Runtime.InteropServices;
namespace iMutter;

/// How much memory iMutter and its models use, on the graphics card too.
static unsafe class Memory {
    [DllImport("pdh", CharSet = CharSet.Unicode)] private static extern int PdhOpenQueryW(string? source, nint user, out nint query);
    [DllImport("pdh", CharSet = CharSet.Unicode)] private static extern int PdhAddEnglishCounterW(nint query, string path, nint user, out nint counter);
    [DllImport("pdh")] private static extern int PdhCollectQueryData(nint query);
    [DllImport("pdh", CharSet = CharSet.Unicode)] private static extern int PdhGetFormattedCounterArrayW(nint counter, uint format, ref uint size, out uint count, void* items);
    [DllImport("pdh")] private static extern int PdhCloseQuery(nint query);
    [StructLayout(LayoutKind.Sequential)] private struct One { public nint Name; public uint Status; public long Value; }

    private static long OnCard(int pid) {
        long all = 0;
        if (PdhOpenQueryW(null, 0, out var q) != 0) return 0;
        try {
            List<nint> counters = [];
            foreach (var kind in new[] { "Dedicated", "Shared" }) if (PdhAddEnglishCounterW(q, $@"\GPU Process Memory(pid_{pid}_*)\{kind} Usage", 0, out var c) == 0) counters.Add(c);
            if (counters.Count == 0 || PdhCollectQueryData(q) != 0) return 0;
            foreach (var c in counters) {
                uint size = 0; PdhGetFormattedCounterArrayW(c, 0x400, ref size, out _, null); if (size == 0) continue;
                var b = new byte[size]; fixed (byte* p = b) if (PdhGetFormattedCounterArrayW(c, 0x400, ref size, out var n, p) == 0) for (int i = 0; i < n; i++) all += ((One*)p)[i].Value;
            }
        } finally { PdhCloseQuery(q); }
        return all;
    }
    public static long Used() {
        long all = 0;
        try { using var me = Process.GetCurrentProcess(); all += me.PrivateMemorySize64; } catch { }
        if (LanguageModel.Shared.ProcessId is int id) try { using var p = Process.GetProcessById(id); long card = OnCard(id); all += Math.Max(p.PrivateMemorySize64, card) == card ? card + Math.Min(p.PrivateMemorySize64, 600L << 20) : p.PrivateMemorySize64; } catch { }
        return all;
    }
    public static double Whole => GC.GetGCMemoryInfo().TotalAvailableMemoryBytes / (double)(1L << 30);
}
