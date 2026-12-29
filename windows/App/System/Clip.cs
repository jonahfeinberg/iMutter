using System.Runtime.InteropServices;
namespace iMutter;

/// The clipboard. Pasting is how longer text gets into other apps, and what the person had copied is put back afterwards.
static class Clip {
    private static readonly uint quiet = Native.RegisterClipboardFormatW("ExcludeClipboardContentFromMonitorProcessing"), history = Native.RegisterClipboardFormatW("CanIncludeInClipboardHistory"), cloud = Native.RegisterClipboardFormatW("CanUploadToCloudClipboard");
    private const uint unicode = 13;

    private static bool Open() { for (int i = 0; i < 12; i++) { if (Native.OpenClipboard(0)) return true; Thread.Sleep(8); } return false; }
    private static bool Put(uint format, ReadOnlySpan<byte> data) {
        var h = Native.GlobalAlloc(2, (nuint)Math.Max(1, data.Length));
        if (h == 0) return false;
        unsafe { data.CopyTo(new Span<byte>((void*)Native.GlobalLock(h), data.Length)); }
        Native.GlobalUnlock(h);
        if (Native.SetClipboardData(format, h) != 0) return true;
        Native.GlobalFree(h);
        return false;
    }

    public static string? Read() {
        if (!Open()) return null;
        try {
            var h = Native.GetClipboardData(unicode); if (h == 0) return null;
            var p = Native.GlobalLock(h); if (p == 0) return null;
            try { return Marshal.PtrToStringUni(p); } finally { Native.GlobalUnlock(h); }
        } finally { Native.CloseClipboard(); }
    }

    /// `passing` text is only there for a moment, so it's kept out of the clipboard history.
    public static bool Write(string text, bool passing = false) {
        if (!Open()) return false;
        try {
            Native.EmptyClipboard();
            bool worked = Put(unicode, MemoryMarshal.AsBytes((text.Replace("\r\n", "\n").Replace("\n", "\r\n") + "\0").AsSpan()));
            if (passing) { Put(quiet, new byte[4]); Put(history, new byte[4]); Put(cloud, new byte[4]); }
            return worked;
        } finally { Native.CloseClipboard(); }
    }

    /// Everything on the clipboard that can be copied. Pictures come along as plain bitmaps.
    public static unsafe List<(uint Format, byte[] Data)>? Save() {
        if (!Open()) return null;
        try {
            List<(uint, byte[])> o = []; long all = 0;
            // The first of these are drawing handles, which Windows makes again by itself from what's next to them.
            for (uint f = Native.EnumClipboardFormats(0); f != 0; f = Native.EnumClipboardFormats(f)) {
                if (f is 2 or 3 or 9 or 14 or (>= 0x80 and <= 0x8E) or (>= 0x300 and <= 0x3FF)) continue;
                var h = Native.GetClipboardData(f); if (h == 0) continue;
                long size = (long)Native.GlobalSize(h); if (size <= 0 || (all += size) > 200_000_000) continue;
                var p = Native.GlobalLock(h); if (p == 0) continue;
                try { o.Add((f, new ReadOnlySpan<byte>((void*)p, (int)size).ToArray())); } finally { Native.GlobalUnlock(h); }
            }
            return o;
        } finally { Native.CloseClipboard(); }
    }
    public static void Restore(List<(uint Format, byte[] Data)> old) {
        if (!Open()) return;
        try { Native.EmptyClipboard(); foreach (var (f, data) in old) Put(f, data); } finally { Native.CloseClipboard(); }
    }
}
