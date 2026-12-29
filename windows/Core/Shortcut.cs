namespace iMutter;

/// Keys to hold while talking. `Key` is a Windows key code, or 0 for only the keys around it, like Ctrl and Windows.
public sealed record Shortcut(int Key = 0, bool Control = false, bool Alt = false, bool Shift = false, bool Win = false) {
    public static readonly Shortcut Talk = new(Control: true, Win: true);
    public static readonly Shortcut Literal = new(Control: true, Shift: true, Win: true);
    /// Good ones that nothing else uses.
    public static readonly Shortcut RightControl = new(0xA3);

    private static readonly Dictionary<int, string> named = new() {
        [0x20] = "Space", [0x0D] = "Enter", [0x09] = "Tab", [0x08] = "Backspace", [0xC0] = "`", [0x14] = "Caps Lock", [0x91] = "Scroll Lock", [0x13] = "Pause", [0x2D] = "Insert", [0x2E] = "Delete", [0x24] = "Home", [0x23] = "End", [0x21] = "Page Up", [0x22] = "Page Down", [0x25] = "←", [0x26] = "↑", [0x27] = "→", [0x28] = "↓", [0x5D] = "Menu",
        [0xA3] = "Right Ctrl", [0xA5] = "Right Alt", [0xA1] = "Right Shift", [0x5C] = "Right Windows", [0xBA] = ";", [0xBB] = "=", [0xBC] = ",", [0xBD] = "-", [0xBE] = ".", [0xBF] = "/", [0xDB] = "[", [0xDC] = "\\", [0xDD] = "]", [0xDE] = "'",
    };
    /// Can be held by themselves without getting in the way of typing.
    private bool IsAlone => Key is 0xA3 or 0xA5 or 0x5C or 0x91 or 0x13 or 0x2D or 0x14 or 0x5D || Key is >= 0x70 and <= 0x87;
    /// The letter on this person's own keyboard layout. Windows fills this in.
    public static Func<int, string?> NameOf = _ => null;
    public string KeyName => Key == 0 ? "" : named.TryGetValue(Key, out var n) && Key < 0xBA ? n : Key is >= 0x70 and <= 0x87 ? $"F{Key - 0x6F}" : Key is >= 0x60 and <= 0x69 ? $"Numpad {Key - 0x60}" : NameOf(Key) ?? n ?? (Key is >= 0x30 and <= 0x5A ? ((char)Key).ToString() : $"Key {Key}");
    public List<string> Labels { get { List<string> o = []; if (Control) o.Add("Ctrl"); if (Alt) o.Add("Alt"); if (Shift) o.Add("Shift"); if (Win) o.Add("Windows"); if (Key != 0) o.Add(KeyName); return o; } }
    /// "Ctrl and Windows"
    public string Words { get { var l = Labels; return l.Count > 2 ? l.SkipLast(1).Joined(", ") + " and " + l[^1] : l.Joined(" and "); } }
    private int Count => (Control ? 1 : 0) + (Alt ? 1 : 0) + (Shift ? 1 : 0) + (Win ? 1 : 0);

    /// Why this can't be used, or nil when it's fine.
    public string? Problem {
        get {
            if (Key == 0x1B) return "Esc is for canceling.";
            if (Key == 0) return Count < 2 ? "Hold at least two of those together, or add another key." : !Win && !Control ? "Windows already uses that one. Try adding Ctrl." : null;
            if (IsAlone) return Key == 0x73 && Alt ? "Windows already uses that one." : null;
            if (Count == 0 || (Shift && Count == 1)) return "Add Ctrl, Alt or the Windows key, or you couldn’t type that key anymore.";
            if (Alt && Key is 0x09 or 0x20 && Alt || (Control && Alt && Key == 0x2E)) return "Windows already uses that one.";
            if (Win && !Control && !Alt) return "Windows already uses that one. Try adding Ctrl or Alt.";
            if (Control && !Alt && !Win && Key != 0x20) return "Apps already use that one. Try adding Alt or the Windows key.";
            if (Alt && !Control && !Win) return "Apps already use that one. Try adding Ctrl or the Windows key.";
            return null;
        }
    }
}
