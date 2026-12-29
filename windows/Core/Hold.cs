namespace iMutter;

/// Decides what the talk keys mean. Holding them talks; tapping twice keeps listening until the next tap.
///
/// It doesn't touch Windows itself, so it can be tested: key presses go in, and what to do about them comes out.
public sealed class Hold {
    public const int Escape = 0x1B, Dummy = 0xE8;
    public Action<bool> OnStart = _ => { };
    public Action OnStop = () => { }, OnTap = () => { }, OnAbort = () => { }, OnHandsFree = () => { }, OnDisturb = () => { };
    /// Shift was added right after, so it's the other shortcut.
    public Action OnLiteral = () => { };
    /// True when there was something to cancel.
    public Func<bool> OnEscape = () => false;
    /// Set while the person is choosing new keys. Gets the next key press instead of the app in front.
    public Action<Shortcut>? Recorder;
    public Func<(Shortcut Talk, Shortcut? Literal)> Keys = () => (Shortcut.Talk, Shortcut.Literal);
    /// What Windows thinks is down. Presses can go missing, like the end of Win+L on the lock screen.
    public Func<int, bool>? IsReallyDown;

    public readonly record struct Send(int Key, bool Down);
    public readonly record struct Verdict(bool Swallow, List<Send>? Sends = null);

    /// Keys that are physically down, and those the app in front doesn't know about.
    private readonly HashSet<int> down = [], hidden = [];
    private Shortcut? held; private bool isHandsFree, isGivenBack; private double pressedAt = -9, tappedAt = -9;
    /// While choosing keys: every modifier that was down at some point, and whether a key already ended it.
    private Shortcut most = new(); private int lastModifier; private bool isRecorded;
    public bool IsHeld => held != null;

    private static bool IsControl(int k) => k is 0xA2 or 0xA3 or 0x11; private static bool IsAlt(int k) => k is 0xA4 or 0xA5 or 0x12;
    private static bool IsShift(int k) => k is 0xA0 or 0xA1 or 0x10; private static bool IsWin(int k) => k is 0x5B or 0x5C;
    public static bool IsModifier(int k) => IsControl(k) || IsAlt(k) || IsShift(k) || IsWin(k);
    private Shortcut Around(int key) => new(key, down.Any(k => k != key && IsControl(k)), down.Any(k => k != key && IsAlt(k)), down.Any(k => k != key && IsShift(k)), down.Any(k => k != key && IsWin(k)));

    /// Dictation ended some other way.
    public void Reset() { held = null; isHandsFree = false; }
    /// The PC was locked or asleep, so nothing about the keys is sure any more.
    public void Forget() { Reset(); down.Clear(); hidden.Clear(); most = new(); isRecorded = false; tappedAt = -9; }

    private bool Fits(Shortcut s, int key) => s.Key == 0 ? IsModifier(key) && down.All(IsModifier) && Around(0) == s : key == s.Key && Around(key) == s;
    private bool IsStillHeld(Shortcut s) => (s.Key == 0 || down.Contains(s.Key) || s.Key != 0 && (s.Control || s.Alt || s.Win)) && Around(s.Key) is var a && (!s.Control || a.Control) && (!s.Alt || a.Alt) && (!s.Win || a.Win) && (s.Key == 0 || down.Contains(s.Key));

    public Verdict Handle(int key, bool isDown, double now) {
        if (!isDown) {
            down.Remove(key);
            bool wasHidden = hidden.Remove(key);
            if (Recorder != null) { Recorded(key); return new(wasHidden); }
            if (held != null && !IsStillHeld(held)) Release(now);
            return new(wasHidden);
        }
        if (IsReallyDown != null) down.RemoveWhere(k => k != key && !hidden.Contains(k) && !IsReallyDown(k));
        bool again = !down.Add(key);
        if (Recorder != null) return Record(key, again);
        if (again) return new(hidden.Contains(key));

        var (talk, literal) = Keys();
        bool isLiteral = literal != null && Fits(literal, key);
        if (isLiteral || Fits(talk, key)) {
            if (held != null) {
                // Shift came a little later than the rest.
                if (isLiteral && held != literal && now - pressedAt < 0.6 && !isHandsFree) { held = literal; OnLiteral(); }
                hidden.Add(key);
                return new(true);
            }
            held = isLiteral ? literal : talk; pressedAt = now; isGivenBack = false;
            // The app in front hears that nothing is held, so what gets typed isn't a shortcut to it.
            // The dummy key keeps Windows from thinking its own key was tapped, which would open Start.
            List<Send> sends = [];
            var known = down.Where(k => k != key && IsModifier(k) && !hidden.Contains(k)).ToList();
            if (known.Count > 0) { sends.Add(new(Dummy, true)); sends.Add(new(Dummy, false)); foreach (var k in known) { sends.Add(new(k, false)); hidden.Add(k); } }
            hidden.Add(key);
            if (isHandsFree) { Reset(); OnStop(); }
            else if (now - tappedAt < 0.4) { isHandsFree = true; tappedAt = -9; OnHandsFree(); }
            else OnStart(isLiteral);
            return new(true, sends);
        }
        // Ctrl+Win and then an arrow: that's Windows changing desktops, and it gets its keys back.
        if (held is { Key: 0 } && !isHandsFree && now - pressedAt < 0.6 && !isGivenBack) {
            isGivenBack = true; held = null; tappedAt = -9;
            OnAbort();
            List<Send> sends = [];
            foreach (var k in down.Where(k => k != key && hidden.Contains(k)).OrderBy(k => IsWin(k) ? 1 : 0).ToList()) { hidden.Remove(k); sends.Add(new(k, true)); }
            sends.Add(new(key, true));
            return new(true, sends);
        }
        if (IsModifier(key)) return new(false);
        if (key == Escape && OnEscape()) { Reset(); hidden.Add(key); return new(true); }
        OnDisturb();
        return new(false);
    }

    private void Release(double now) {
        held = null;
        if (isHandsFree) return;
        if (now - pressedAt < 0.25) { tappedAt = now; OnTap(); } else OnStop();
    }

    // MARK: Choosing new keys

    private Verdict Record(int key, bool again) {
        hidden.Add(key);
        if (again || isRecorded) return new(true);
        if (IsModifier(key)) { if (down.Count == 1) most = new(); lastModifier = key; var a = Around(0); most = new(0, most.Control || a.Control, most.Alt || a.Alt, most.Shift || a.Shift, most.Win || a.Win); return new(true); }
        isRecorded = true;
        Recorder!(Around(key));
        return new(true);
    }
    private void Recorded(int key) {
        if (down.Count > 0) return;
        var was = most; bool done = isRecorded; most = new(); isRecorded = false;
        if (done || !IsModifier(key) || was == new Shortcut()) return;
        // One modifier on the right by itself is a key like any other.
        bool isOne = new[] { was.Control, was.Alt, was.Shift, was.Win }.Count(b => b) == 1;
        Recorder!(isOne && lastModifier is 0xA3 or 0xA5 or 0x5C ? new(lastModifier) : was);
    }
}
