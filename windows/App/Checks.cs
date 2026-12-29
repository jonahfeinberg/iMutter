using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
namespace iMutter;

/// Tries the parts that need a real Windows: keys, typing into other apps, the clipboard, clicking, listening.
/// `iMutter.exe --check keys type clip ui speech talk`
static class Checks {
    private static int good, bad;
    private static void Is(string what, bool ok, string more = "") { if (ok) good++; else bad++; Console.WriteLine($"{(ok ? "  ok  " : "WRONG ")} {what}{(more == "" ? "" : "  | " + more.Replace("\n", "⏎"))}"); }
    private static void Is(string what, string got, string want) => Is(what, got == want, got == want ? "" : $"got “{got}”, wanted “{want}”");
    private static async Task<bool> Until(Func<bool> what, double seconds = 5) { var end = DateTime.Now.AddSeconds(seconds); while (DateTime.Now < end) { if (what()) return true; await Task.Delay(25); } return what(); }

    public static int Run(string[] args) {
        if (args.Length == 0 || args[0] == "hello") { Console.WriteLine("hello from iMutter " + Updates.Version); return 0; }
        if (args[0] == "clean") { Console.WriteLine(new Composer(new()).PlainOf(args.Skip(1).Joined(" "))); return 0; }
        // Nobody's real settings.
        if (Environment.GetEnvironmentVariable("IMUTTER_HOME") is null or "") Environment.SetEnvironmentVariable("IMUTTER_HOME", Paths.Make(Path.Combine(Path.GetTempPath(), "imutter-check-" + Environment.ProcessId)));
        Main.Prepare();
        Main.Post(async () => {
            foreach (var name in args) {
                Console.WriteLine($"\n== {name}"); var from = DateTime.Now;
                try {
                    var job = name switch { "keys" => KeysWork(), "type" => TypeWorks(), "clip" => ClipWorks(), "ui" => UiWorks(), "speech" => SpeechWorks(), "talk" => TalkWorks(), "sound" => SoundWorks(), "apps" => AppsWork(), "shots" => ShotsWork(), "edge" => EdgeWorks(), "brain" => BrainWorks(), "voice" => VoiceWorks(), "links" => LinksWork(), "timers" => TimersWork(), "long" => LongWorks(), "remove" => RemoveWorks(), "mic" => MicWorks(), "music" => MusicWorks(), _ => Task.CompletedTask };
                    await job.WaitAsync(TimeSpan.FromMinutes(name == "brain" ? 25 : 12));
                } catch (Exception e) { Is(name + " finished", false, e.ToString()); }
                Console.WriteLine($"   {(DateTime.Now - from).TotalSeconds:0.0} s");
            }
            Dispatcher.CurrentDispatcher.InvokeShutdown();
        });
        Dispatcher.Run();
        Keys.End(); LanguageModel.Shared.Unload();
        Console.WriteLine($"\n{good} right, {bad} wrong");
        Environment.Exit(bad == 0 ? 0 : 1);
        return 0;
    }

    /// Made-up keys, the way another program would press them.
    private static void Real(int key, bool down) => Keys.Send(new Native.Input { Type = 1, Is = new() { Key = new() { Key = (ushort)key, Scan = (ushort)Native.MapVirtualKeyW((uint)key, 0), Flags = (down ? 0u : 2u) | (key is 0x5B or 0x5C or 0xA3 ? 1u : 0) } } });
    private const int ctrl = 0xA2, win = 0x5B, shift = 0xA0;

    private static async Task KeysWork() {
        Keys.CountsMadeUp = true;
        Keys.Begin();
        List<string> seen = [];
        var h = Keys.Hold; void Say(string s) { lock (seen) seen.Add(s); } string All() { lock (seen) return seen.Joined(" "); } void New() { lock (seen) seen.Clear(); }
        h.OnStart = l => Say(l ? "literal" : "start"); h.OnStop = () => Say("stop"); h.OnTap = () => Say("tap"); h.OnAbort = () => Say("abort"); h.OnHandsFree = () => Say("free"); h.OnLiteral = () => Say("literal"); h.OnDisturb = () => { }; h.OnEscape = () => { Say("escape"); return true; };
        Is("the keyboard is being watched", Keys.IsRunning);
        Real(ctrl, true); await Task.Delay(30); Real(win, true); await Task.Delay(700); Real(win, false); await Task.Delay(20); Real(ctrl, false); await Task.Delay(300);
        Is("holding Ctrl and Windows", All(), "start stop"); New();
        Is("nothing stays held", !new[] { ctrl, win, shift, 0xA3, 0x5C }.Any(k => Native.GetAsyncKeyState(k) < 0));
        Is("the Start menu stays closed", Ui.Front?.Exe is not ("searchhost" or "startmenuexperiencehost"), Ui.Front?.Exe ?? "none");
        await Task.Delay(700);
        Real(ctrl, true); Real(win, true); await Task.Delay(60); Real(ctrl, false); Real(win, false); await Task.Delay(120); Real(ctrl, true); Real(win, true); await Task.Delay(60); Real(win, false); Real(ctrl, false); await Task.Delay(300);
        Is("two taps", All().Contains("free"), All()); New();
        h.Reset(); await Task.Delay(700);
        Real(ctrl, true); Real(shift, true); Real(win, true); await Task.Delay(700); Real(win, false); Real(shift, false); Real(ctrl, false); await Task.Delay(300);
        Is("the literal keys", All().Contains("literal") && All().EndsWith("stop", StringComparison.Ordinal), All()); New();
        Is("nothing stays held", !new[] { ctrl, win, shift }.Any(k => Native.GetAsyncKeyState(k) < 0));
        Shortcut? got = null; Keys.Record(s => got = s); Real(ctrl, true); Real(0x77, true); await Task.Delay(50); Real(0x77, false); Real(ctrl, false);
        await Until(() => got != null, 2); Is("choosing new keys", got?.Words ?? "nothing", "Ctrl and F8"); Keys.StopRecording();
    }

    /// A window with a few boxes in it, in the way other apps make them.
    private static (Window, TextBox, RichTextBox, PasswordBox) Boxes() {
        var a = new TextBox { AcceptsReturn = true, Height = 90, Name = "Notes", TextWrapping = TextWrapping.Wrap }; var b = new RichTextBox { Height = 90 }; var c = new PasswordBox();
        var w = new Window { Title = "Check boxes", Width = 500, Height = 400, Topmost = true, Content = new StackPanel { Children = { a, b, c } } };
        w.Show(); w.Activate();
        return (w, a, b, c);
    }

    private static async Task TypeWorks() {
        var (w, a, b, c) = Boxes(); await Task.Delay(400);
        await Ui.Bring(new System.Windows.Interop.WindowInteropHelper(w).Handle);
        a.Focus(); a.Text = "Before. "; a.CaretIndex = a.Text.Length; await Task.Delay(200);
        var f = await TypingField.Make();
        Is("finds the box", f?.Element != null, f?.Place.Bundle ?? "nil");
        if (f == null) return;
        Is("reads what's before the cursor", f.Place.Before ?? "nil", "Before. ");
        Is("types a little", await f.Write("Héllo 🎉"), a.Text); await Task.Delay(150); Is("it's there", a.Text, "Before. Héllo 🎉");
        Is("changes the end", await f.Write("Héllo 👩‍🚀 you")); await Task.Delay(150); Is("it's there", a.Text, "Before. Héllo 👩‍🚀 you");
        Clip.Write("mine");
        var longer = "Héllo you. This is quite a bit longer, so it gets pasted.\nWith a second line."; Is("pastes longer text", await f.Write(longer)); await Task.Delay(300);
        Is("it's there", a.Text.Replace("\r\n", "\n"), "Before. " + longer);
        await Task.Delay(1000); Is("the clipboard is back", Clip.Read() ?? "nil", "mine");
        Is("knows its own text", await f.CurrentText() ?? "nil", longer);
        a.Text = a.Text.Replace("longer", "larger"); a.CaretIndex = a.Text.Length; await Task.Delay(100);
        Is("sees a fix by hand", await f.CurrentText() ?? "nil", longer.Replace("longer", "larger"));
        Is("won't change what it didn't type", !(f.IsDisturbed) && await Disturbed(f));
        a.Clear(); a.Text = "one two three"; a.Select(4, 3); await Task.Delay(100);
        f = await TypingField.Make(); Is("reads the selection", f?.Selection ?? "nil", "two"); Is("replaces it", await f!.ReplaceSelection("2")); await Task.Delay(150); Is("it's there", a.Text, "one 2 three");
        a.Clear(); f = await TypingField.Make(); Is("an empty box", f?.Place.Before ?? "nil", "");
        b.Focus(); await Task.Delay(150); f = await TypingField.Make(); Is("a rich box", f?.Element != null); if (f != null) { await f.Write("Some bold words here, please."); await Task.Delay(300); Is("bold", await f.Bold(["bold words"])); await Task.Delay(300); Is("it's there", new System.Windows.Documents.TextRange(b.Document.ContentStart, b.Document.ContentEnd).Text.Trim(), "Some bold words here, please."); }
        c.Focus(); await Task.Delay(150); f = await TypingField.Make(); Is("notices a password", f?.IsPassword == true);
        w.Close();
        static async Task<bool> Disturbed(TypingField f) { f.Disturb(); return !await f.Write("nope") && !await f.ReturnIfPossible(); }
        // The same in a real app.
        using var p = Process.Start(new ProcessStartInfo("notepad.exe") { UseShellExecute = true });
        await Until(() => Ui.Front?.Exe == "notepad", 15); await Task.Delay(1500);
        f = await TypingField.Make(); Is("Notepad", f is { Place.Bundle: "notepad", Element: not null }, f?.Place.Bundle ?? "nil");
        if (f != null) {
            Is("types in Notepad", await f.Write("Let’s meet Tuesday")); await Task.Delay(400);
            Is("changes it", await f.Write("Let’s meet Thursday, and bring the blue folder with you.")); await Task.Delay(600);
            Is("it's there", await f.CurrentText() ?? "nil", "Let’s meet Thursday, and bring the blue folder with you.");
            Is("picks up where it was", await (await TypingField.Make())!.Resume(f));
            await f.Write("");
        }
        foreach (var x in Process.GetProcessesByName("notepad")) try { x.Kill(); } catch { }
    }

    private static async Task ClipWorks() {
        Is("writes", Clip.Write("Héllo\nthere")); Is("reads", (Clip.Read() ?? "nil").Replace("\r\n", "\n"), "Héllo\nthere");
        var shot = new System.Windows.Media.Imaging.WriteableBitmap(20, 10, 96, 96, System.Windows.Media.PixelFormats.Bgr32, null); Clipboard.SetImage(shot); await Task.Delay(100);
        var saved = Clip.Save(); Is("keeps a picture", saved is { Count: > 0 }, saved?.Count.ToString() ?? "nil");
        Clip.Write("passing", true); if (saved != null) Clip.Restore(saved); Is("puts it back", Clipboard.ContainsImage() && Clipboard.GetImage()?.PixelWidth == 20);
    }

    private static async Task UiWorks() {
        int pressed = 0; bool isOn = false;
        var b = new Button { Content = "Save changes" }; b.Click += (_, _) => pressed++; var k = new CheckBox { Content = "Remember me" }; k.Checked += (_, _) => isOn = true;
        var list = new TabControl { Items = { new TabItem { Header = "First things", Content = "a" }, new TabItem { Header = "Second things", Content = "b" } } };
        var w = new Window { Title = "Check buttons", Width = 460, Height = 340, Topmost = true, Content = new StackPanel { Children = { new TextBlock { Text = "Pick what to do" }, b, k, list, new Button { Content = "Delete everything" } } } }; w.Show();
        var handle = new System.Windows.Interop.WindowInteropHelper(w).Handle; await Ui.Bring(handle); await Task.Delay(400);
        // Clicker leaves iMutter's own windows alone, so this asks one step further in.
        var (all, loose) = await Task.Run(() => Ui.Gather(handle)); var names = all.Select(a => Clicking.Label(a.Seen)).ToList();
        Is("sees what's on the screen", new[] { "Save changes", "Remember me", "Second things", "Delete everything" }.All(names.Contains), names.Joined(", "));
        Is("sees the loose words", loose.Any(l => l.Names.Contains("Pick what to do")));
        async Task Press(string said) { var hit = await Clicking.Decide(said, all.Select(a => a.Seen).ToList()); if (hit is var (i, _)) await Task.Run(() => Ui.Press(all[i].Element, all[i].Seen.Role)); await Task.Delay(200); }
        await Press("save changes"); Is("presses a button", pressed == 1); await Press("remember me"); Is("ticks a box", isOn); await Press("second things"); Is("changes tabs", list.SelectedIndex == 1);
        w.Close();
        // A real page in a real browser.
        var page = Path.Combine(Path.GetTempPath(), "imutter-page.html"); File.WriteAllText(page, "<!doctype html><title>Whale facts</title><h1>Whales</h1><p>Whales are big, says Priya Raman.</p><button onclick=\"document.title='Pressed it'\">Show more whales</button><h3><a href='#x'>Blue whales are the biggest animals</a></h3><h2>Start a new document</h2><div role=listbox><div role=option tabindex=-1 style='width:150px;height:60px' onmousedown='down=1' onmouseup=\"if(window.down)document.title='New doc'\"><p>Blank document</p></div><div role=option tabindex=-1 style='width:150px;height:60px'><p>Letter</p></div></div><textarea id=t autofocus placeholder='Write a comment'></textarea>");
        Process.Start(new ProcessStartInfo("msedge.exe", $"--no-first-run --no-default-browser-check --user-data-dir=\"{Path.Combine(Path.GetTempPath(), "imutter-edge")}\" \"file:///{page.Replace('\\', '/')}\"") { UseShellExecute = true });
        await Until(() => Ui.Windows().Any(x => x.Exe == "msedge" && x.Title.StartsWith("Whale", StringComparison.Ordinal)), 40); var edge = Ui.Windows().FirstOrDefault(x => x.Exe == "msedge");
        Is("the browser opened", edge != null, Ui.Windows().Select(x => x.Exe + ": " + x.Title).Joined(" / ")); if (edge == null) return;
        await Task.Delay(1500); await Ui.Bring(edge.Handle); await Task.Delay(800);
        // A page that was just opened doesn't always give the keyboard to its box.
        await Ui.Ask(() => { var box = Ui.Auto.ElementFromHandle(edge.Handle).FindFirst(Interop.UIAutomationClient.TreeScope.TreeScope_Descendants, Ui.Auto.CreateAndCondition(Ui.Auto.CreatePropertyCondition(Ui.PType, Ui.Edit), Ui.Auto.CreatePropertyCondition(Ui.PName, "Write a comment"))); box?.SetFocus(); return box; }, 5000); await Task.Delay(400);
        var f = await TypingField.Make(); if (f?.Element == null) { await Task.Delay(1500); f = await TypingField.Make(); }
        Is("a box on a page", f?.Element != null); Is("its hint isn't text", f?.Place.Before ?? "nil", "");
        if (f != null) {
            await f.Write("Hello whales, this is longer than a few letters.\nSecond line."); await Task.Delay(500); Is("types on a page", await f.CurrentText() ?? "nil", "Hello whales, this is longer than a few letters.\nSecond line.");
            await f.Write("Hello whales, this is longer than a few words."); await Task.Delay(500); Is("changes it", await f.CurrentText() ?? "nil", "Hello whales, this is longer than a few words.");
            var screen = await ScreenReader.Read(f); Is("reads around it", screen.Text.Contains("Priya Raman"), screen.Text.Prefix(200)); Is("knows what kind of box it is", screen.Box.ToString(), nameof(Box.Text));
        }
        var tile = await Clicker.Find("new document"); Is("the tile, not the title above it", tile == null ? "nil" : $"{tile.Name} {tile.Role}", "Blank document Row");
        if (tile != null) { await Clicker.Click(tile); await Task.Delay(600); Is("and it really gets clicked", Native.TitleOf(edge.Handle).StartsWith("New doc", StringComparison.Ordinal), Native.TitleOf(edge.Handle)); }
        var from = DateTime.Now; var hit = await Clicker.Find("show more whales"); Is("finds a button on a page", hit?.Name ?? "nil", "Show more whales"); Console.WriteLine($"   looking took {(DateTime.Now - from).TotalMilliseconds:0} ms");
        if (hit != null) { await Clicker.Click(hit); await Task.Delay(600); Is("clicks it", Native.TitleOf(edge.Handle).StartsWith("Pressed it", StringComparison.Ordinal), Native.TitleOf(edge.Handle)); }
        Is("finds a title", (await Clicker.Find("blue whales"))?.Name ?? "nil", "Blue whales are the biggest animals");
        Is("new tab", Actions.Perform(Move.NewTab) is Result.Done); await Task.Delay(1500);
        var tab = await Tabs.Current(); Is("sees the tabs", tab != null, tab?.Title ?? "nil");
        var went = await Tabs.Go("pressed"); Is("goes to a tab", went is Result.Done, went.ToString()!); await Task.Delay(700); Is("it's there", Native.TitleOf(edge.Handle).StartsWith("Pressed it", StringComparison.Ordinal), Native.TitleOf(edge.Handle));
        await Actions.Run([new Order.DoMove(Move.Down)], new() { Window = edge.Handle, Pid = edge.Pid });
        foreach (var x in Process.GetProcessesByName("msedge")) try { x.Kill(); } catch { }
    }

    private static async Task AppsWork() {
        Apps.Refresh(); await Until(() => Apps.All.Count > 5, 20); Is("knows the apps", Apps.All.Count > 5, Apps.All.Take(12).Select(a => a.Name).Joined(", "));
        var pad = Apps.All.FirstOrDefault(a => a.Name == "Notepad"); Is("has Notepad", pad != null); if (pad == null) return;
        var (r, back) = await Actions.Run([new Order.Open(pad)], new() { Window = 0, Pid = 0 }); Is("opens it", r is Result.Done, r.ToString()); await Task.Delay(500); Is("it's in front", Ui.Front?.Exe ?? "nil", "notepad");
        Is("makes it big", Actions.Perform(Move.Fullscreen) is Result.Done); await Task.Delay(400); Is("it's big", Native.IsZoomed(Native.GetForegroundWindow()));
        await back(); await Task.Delay(1200); Is("closes it again", Apps.WindowsOf(pad).Count == 0);
        foreach (var x in Process.GetProcessesByName("notepad")) try { x.Kill(); } catch { }
    }

    private static async Task SoundWorks() {
        Is("every sound is there", Enum.GetValues<Sounds>().Where(s => s != Sounds.Off).All(s => File.Exists(Chime.PathOf(Chime.Kind.Start, s)) && File.Exists(Chime.PathOf(Chime.Kind.Stop, s)) && File.Exists(Chime.PathOf(Chime.Kind.Error, s))));
        Is("sound shapes", Chime.Shape(Sounds.Murmur).Max() > 0.5);
        Console.WriteLine($"   microphones: {AudioDevices.Inputs().Select(i => i.Name).Joined(", ")}; speakers: {Music.Volume}; music: {Music.IsAround}");
        Chime.Play(Chime.Kind.Start); Hush.Begin(); await Task.Delay(300); Hush.End(); await Task.Delay(100); Is("muting ends", !Hush.IsOn);
    }

    private static string Wav(string name) => Path.Combine(Environment.GetEnvironmentVariable("IMUTTER_SOUNDS") ?? ".", name + ".wav");
    private static async Task<float[]> Load(string name) { List<float> o = []; using var s = Transcriber.Sound.Open(Wav(name)); await foreach (var p in s.Parts(default)) o.AddRange(p); return [.. o]; }

    private static async Task SpeechWorks() {
        var from = DateTime.Now; await SpeechEngine.Shared.Load(); Console.WriteLine($"   loaded in {(DateTime.Now - from).TotalSeconds:0.0} s");
        var a = await Load("meet"); from = DateTime.Now; var text = await SpeechEngine.Shared.Transcribe(a); Console.WriteLine($"   {a.Length / 16000.0:0.0} s of talking read in {(DateTime.Now - from).TotalSeconds:0.00} s: {text}");
        Is("hears the words", Phrase.Bare(text).Contains("thursday"), text);
        var t = Transcriber.Shared; t.ShowFile(Wav("meet")); await Until(() => !t.IsWorking, 60); Is("transcribes a file", t.State == Transcriber.Stage.Done && Phrase.Bare(t.Words).Contains("thursday"), $"{t.State} {t.Why} {t.Words}");
        await FirstWords();
    }

    /// Someone who starts talking right away, over the start sound. The first word has to survive.
    private static async Task FirstWords() {
        int right = 0, tried = 0, quiet = 0, alone = 0; var c = Settings.Shared.Choices.Sounds;
        static float Noise(int i) => (float)(Math.Sin(i * 12.9898) * 43758.5453 % 1) * 0.0012f;
        static async Task<string> Hear(float[] all, float[] chime) {
            var ears = new LiveListener(chime: chime);
            // The microphone starts a little late.
            for (int at = 2400; at < all.Length; at += 8000) { ears.Add(all[at..Math.Min(all.Length, at + 8000)]); if (at + 8000 < all.Length) await ears.Read(); }
            return (await ears.Finish()).Text;
        }
        foreach (var sound in new[] { Sounds.Murmur, Sounds.Pillow, Sounds.Bubble, Sounds.Velvet }) {
            Settings.Shared.Change(x => x.Sounds = sound); var chime = Chime.Leak()!;
            // Pretend room: the sound itself, then quieter and quieter copies of it.
            var random = new Random(7); var room = new float[640]; room[40] = 0.25f; for (int i = 41; i < 640; i++) room[i] = (random.NextSingle() - 0.5f) * 0.09f * MathF.Exp(-i / 160f);
            void Play(float[] all) { for (int i = 0; i < chime.Length; i++) for (int t = 40; t < 640 && i + t + 320 < all.Length; t++) all[i + t + 320] += chime[i] * room[t]; }
            for (int n = 1; n <= 4; n++) {
                var raw = await Load($"first{n}"); var voice = raw[Math.Max(0, Array.FindIndex(raw, x => Math.Abs(x) > 0.01f) - 160)..];
                foreach (var start in new[] { 0.25, 0.4 }) {
                    int at = (int)(start * 16000); var all = Enumerable.Range(0, at + voice.Length + 12000).Select(Noise).ToArray(); Play(all);
                    for (int i = 0; i < voice.Length; i++) all[at + i] += voice[i] * 0.5f;
                    var got = await Hear(all, chime); tried++;
                    if (Phrase.Bare(got).StartsWith(n == 3 ? "are" : "open", StringComparison.Ordinal)) right++; else Console.WriteLine($"   {sound} {start} first{n}: {got}");
                }
            }
            var nobody = Enumerable.Range(0, 36000).Select(Noise).ToArray(); Play(nobody); var heard = await Hear(nobody, chime); alone++; if (heard == "") quiet++; else Console.WriteLine($"   {sound} alone: {heard}");
        }
        Settings.Shared.Change(x => x.Sounds = c);
        Is("the first word survives the start sound", right >= tried - 1, $"{right} of {tried}"); Is("the start sound alone isn't words", quiet == alone, $"{quiet} of {alone}");
    }

    /// Everything together: keys held, someone talking, and words in Notepad.
    private static async Task TalkWorks() {
        Keys.CountsMadeUp = true; Hold h = Keys.Hold; h.Forget(); Keys.End(); await Task.Delay(100);
        Settings.Shared.Change(c => { c.Sounds = Sounds.Off; c.MutesPc = false; c.DidSetup = true; });
        Keys.Rewire(); await SpeechEngine.Shared.Load();
        Process.Start(new ProcessStartInfo("notepad.exe") { UseShellExecute = true }); await Until(() => Ui.Front?.Exe == "notepad", 15); await Task.Delay(1200);
        async Task<string> Talk(string name, bool isFree = false) {
            var sound = await Load(name); int at = 0; var from = DateTime.MinValue;
            // As fast as a person would say it.
            Microphone.Feed = () => { if (from == DateTime.MinValue) from = DateTime.Now; int now = (int)((DateTime.Now - from).TotalSeconds * 16000); int a = at; at = Math.Max(at, now); return Enumerable.Range(a, at - a).Select(i => i < sound.Length ? sound[i] : 0).ToArray(); };
            Real(ctrl, true); Real(win, true); await Until(() => Dictation.Shared.State == Dictation.Phase.Listening, 3);
            Is($"{name}: listening", Dictation.Shared.State.ToString(), "Listening");
            await Task.Delay((int)(sound.Length / 16.0) + 250);
            Real(win, false); Real(ctrl, false); var let = DateTime.Now;
            await Until(() => Dictation.Shared.State == Dictation.Phase.Thinking, 2); await Until(() => Dictation.Shared.State is Dictation.Phase.Idle or Dictation.Phase.Error, 60);
            Console.WriteLine($"   done {(DateTime.Now - let).TotalSeconds:0.00} s after letting go. {Dictation.Shared.Note?.Title} {Dictation.Shared.Note?.Text}");
            await Task.Delay(500); Microphone.Feed = null;
            return await Dictation.Shared.Field!.CurrentText() ?? "nil";
        }
        var one = await Talk("meet"); Is("the words are typed", Phrase.Bare(one).Contains("thursday"), one);
        var two = await Talk("folder"); Is("and the next ones", Phrase.Bare(two).Contains("folder"), two);
        await Talk("newline"); Is("a sum is answered", (Dictation.Shared.Note?.Text ?? "nil").TrimEnd('%'), "7.56");
        Is("nothing stays held", !new[] { ctrl, win }.Any(k => Native.GetAsyncKeyState(k) < 0));
        foreach (var x in Process.GetProcessesByName("notepad")) try { x.Kill(); } catch { }
    }

    private static async Task ShotsWork() { var (n, lost) = await Shots.Take(); Is("every page shows", n > 60, n.ToString()); Is("the search leads to real settings", lost.Count == 0, lost.Joined(", ")); }

    private static void MouseTo(Native.Point p, uint flags = 0) { Native.SetCursorPos(p.X, p.Y); Keys.Send(new Native.Input { Type = 0, Is = new() { Mouse = new() { X = 0, Y = 0, Flags = 1 | flags } } }); }

    /// The real shape on the real screen: messages, its button, and a file dragged to it.
    private static async Task EdgeWorks() {
        Settings.Shared.Change(c => { c.DidSetup = true; c.Sounds = Sounds.Off; }); Dictation.Shared.HushNote(); Overlay.Begin(); Tray.Begin(); await Task.Delay(300);
        Is("away at first", !Overlay.IsOut); int pressed = 0; Dictation.Shared.Say("Hello there", "Checking", "Press me", stays: true, action: () => pressed++); await Task.Delay(900);
        Is("comes out", Overlay.IsOut); var spot = Overlay.Spot; Is("is on the screen", spot.X > 100 && spot.Y > 100, $"{spot.X},{spot.Y}"); var under = Native.WindowFromPoint(spot); Is("clicks land on it", Native.PidOf(under) == Environment.ProcessId, Native.ClassOf(under)); Is("and count as iMutter's", Keys.IsOurs(spot));
        var before = Native.GetForegroundWindow(); MouseTo(Overlay.ButtonSpot); await Task.Delay(300); Is("notices the mouse", Overlay.IsOver); MouseTo(Overlay.ButtonSpot, 2); await Task.Delay(40); MouseTo(Overlay.ButtonSpot, 4); await Task.Delay(400);
        Is("its button works", pressed == 1); Is("the keyboard stays where it was", Native.GetForegroundWindow() == before); await Task.Delay(900); Is("goes away", !Overlay.IsOut);
        MouseTo(new() { X = 200, Y = 200 }); var menu = Tray.Make(); Is("the menu has everything", menu.Items.Count >= 10, menu.Items.Count.ToString()); menu.IsOpen = true; await Task.Delay(300); Is("the menu opens", menu.IsOpen); menu.IsOpen = false;
        // A file picked up in one window and carried to the side.
        var file = Wav("meet"); if (!File.Exists(file)) return;
        var from = new Window { Left = 100, Top = 200, Width = 300, Height = 200, Topmost = true, Content = new Border { Background = System.Windows.Media.Brushes.LightBlue } }; var handle = (Border)from.Content; handle.MouseLeftButtonDown += (_, _) => DragDrop.DoDragDrop(handle, new DataObject(DataFormats.FileDrop, new[] { Path.GetFullPath(file) }), DragDropEffects.Copy | DragDropEffects.Link); from.Show(); await Task.Delay(400);
        bool cameOut = false; var hand = new Thread(() => { // Dragging holds up the thread it starts on.
            MouseTo(new() { X = 200, Y = 300 }); Thread.Sleep(100); MouseTo(new() { X = 200, Y = 300 }, 2); Thread.Sleep(150);
            for (int i = 1; i <= 40; i++) { MouseTo(new() { X = 200 + (spot.X - 200) * i / 40, Y = 300 + (spot.Y + 40 - 300) * i / 40 }); Thread.Sleep(40); }
            for (int i = 0; i < 12; i++) { MouseTo(new() { X = spot.X - i % 2, Y = spot.Y + 40 }); Thread.Sleep(80); } cameOut = Overlay.IsOut; MouseTo(spot, 4);
        }) { IsBackground = true }; hand.Start(); await Until(() => !hand.IsAlive, 15); Is("comes out for a file", cameOut); await Until(() => Transcriber.Shared.State != Transcriber.Stage.Empty, 4); Is("catches it", Transcriber.Shared.State != Transcriber.Stage.Empty, Transcriber.Shared.State.ToString()); from.Close();
        await Until(() => !Transcriber.Shared.IsWorking, 40); Is("writes it down", Phrase.Bare(Transcriber.Shared.Words).Contains("thursday"), Transcriber.Shared.Why + Transcriber.Shared.Words); Is("shows it in Settings", SettingsWindow.IsOpen); SettingsWindow.Close(); await Task.Delay(800); Is("and goes back in", !Overlay.IsOut); Tray.End();
    }

    /// The real models, gotten the way the app gets them. Slow without a graphics card, so this one's only for special runs.
    private static async Task BrainWorks() {
        var d = Downloads.Shared; var from = DateTime.Now; d.GetAll(); await Task.Delay(500); Is("starts downloading", d.IsDownloading);
        while (d.IsDownloading) { await Task.Delay(15000); Console.WriteLine($"   listening {d.Speech.Kind} {d.Speech.Progress:0%}, understanding {d.Language.Kind} {d.Language.Progress:0%}"); }
        Is("got both", d.IsReady, d.Speech.Why + d.Language.Why); Console.WriteLine($"   downloading took {(DateTime.Now - from).TotalSeconds:0} s"); if (!d.IsReady) return;
        from = DateTime.Now; var m = LanguageModel.Shared; await m.Load(); Is("loads", m.IsLoaded, m.LastWords); Console.WriteLine($"   loading took {(DateTime.Now - from).TotalSeconds:0.0} s, {(m.IsSlow ? "on the processor" : "on the graphics card")}, {Memory.Used() / 1e9:0.0} GB");
        var rules = new CleanRules(); from = DateTime.Now; await Cleaner.WarmUp(rules); Console.WriteLine($"   warming up took {(DateTime.Now - from).TotalSeconds:0.0} s");
        foreach (var (said, want) in new[] { ("Um, let's meet Tuesday, wait, I meant Thursday.", "Let’s meet Thursday."), ("So I was, like, thinking we should get the red one, no, the blue one.", "So I was thinking we should get the blue one.") }) { from = DateTime.Now; var got = await Cleaner.Clean(Rules.Heard(said, new(), new()), rules); Is("cleans up", got.Replace('\'', '’'), want); Console.WriteLine($"   that took {(DateTime.Now - from).TotalSeconds:0.0} s"); }
        m.Unload(); await Task.Delay(1500); Is("gives the memory back", !m.IsLoaded && Process.GetProcessesByName("llama-server").Length == 0);
    }

    /// One voice from another.
    private static async Task VoiceWorks() {
        Is("gets the voice model", await Downloads.Shared.GetVoice(), Downloads.Shared.VoiceModel.Why); Is("nobody's taught yet", !Voice.IsTaught && !Voice.IsReady);
        var from = DateTime.Now; Is("learns a voice", await Voice.Learn(await Load("me"))); Console.WriteLine($"   learning took {(DateTime.Now - from).TotalSeconds:0.0} s"); Is("ready", Voice.IsReady);
        from = DateTime.Now; Is("that's me", await Voice.IsMe(await Load("folder"))); Console.WriteLine($"   checking took {(DateTime.Now - from).TotalSeconds:0.00} s"); Is("that's me too", await Voice.IsMe(await Load("meet")));
        Is("that's someone else", !await Voice.IsMe(await Load("other")));
        Voice.Forget(); Is("forgets", !Voice.IsTaught);
    }

    private static async Task LinksWork() {
        var t = Transcriber.Shared; async Task Go(string link) { t.Clear(); t.Show(link); await Until(() => !t.IsWorking, 150); Console.WriteLine($"   {link}: {t.State}, {t.Name}. {t.Why} {t.Note} {t.Words.Prefix(90)}"); }
        const string sound = "https://archive.org/download/art_of_war_librivox/art_of_war_01-02_sun_tzu_64kb.mp3";
        await Go("not a link at all"); Is("says when it isn't a link", t.State == Transcriber.Stage.Failed && t.Why.Contains("isn’t a link"), t.Why);
        await Go("https://github.com/nothing/here/nope.mp3"); Is("says when it's not there", t.State == Transcriber.Stage.Failed && t.Why.Contains("404"), t.Why);
        t.Clear(); t.Show(sound); await Until(() => t.Words.Length > 60 || !t.IsWorking, 120); Is("a link to a sound", Phrase.Bare(t.Words).Contains("librivox"), $"{t.State} {t.Why} {t.Words.Prefix(120)}"); t.Stop(); Is("stops and keeps the words", t.State == Transcriber.Stage.Done && t.Note.StartsWith("Stopped", StringComparison.Ordinal), t.Note);
        await Go("https://www.youtube.com/watch?v=jNQXAC9IVRw"); Is("asks before getting yt-dlp", t.State == Transcriber.Stage.NeedsHelper, t.State + t.Why);
        var from = DateTime.Now; t.GetHelper(); await Task.Delay(1000); await Until(() => !t.IsWorking, 200); Is("gets yt-dlp", Links.OwnsHelper); Console.WriteLine($"   after {(DateTime.Now - from).TotalSeconds:0} s: {t.State}, {t.Name}. {t.Why} {t.Words.Prefix(90)}");
        // YouTube often turns these computers away, and saying so nicely is all iMutter can do.
        Is("YouTube, or a good reason", t.State == Transcriber.Stage.Done && Phrase.Bare(t.Words).Contains("elephants") || t.Why.Contains("blocking") || t.Why.Contains("signed in"), $"{t.State} {t.Why}");
        await Go("https://www.ted.com/talks/derek_sivers_how_to_start_a_movement"); Is("a page with a video", t.State == Transcriber.Stage.Done && t.Words.Length > 500, $"{t.State} {t.Why}");
        string[] Left() => [.. Directory.GetDirectories(Path.GetTempPath(), "iMutter-*").Where(f => Path.GetFileName(f).Length == 40)]; await Until(() => Left().Length == 0, 4); Is("leaves nothing behind", Left().Length == 0, Left().SelectMany(f => Directory.GetFiles(f)).Joined(", ")); Links.RemoveHelper(); Is("removes yt-dlp", !Links.OwnsHelper); t.Clear(); SettingsWindow.Close();
    }

    private static async Task TimersWork() {
        var d = Dictation.Shared; var t = Timers.Shared; var saved = Path.Combine(Paths.Root, "timers.json"); d.HushNote(); var field = new TypingField { Window = 0, Pid = 0 };
        async Task<Result?> Say(string s) => Orders.Read(s, new() { HasTimer = t.Items.Count > 0, HasRung = t.HasRung }) is { } o ? (await Actions.Run(o, field)).Item1 : null;
        Is("sets a timer", await Say("Set a pasta timer for 3 seconds.") is Result.Done or Result.Answer && t.Items.Count == 1, t.Items.Select(i => i.Title).Joined(", ")); Is("it's saved", File.Exists(saved));
        Is("doesn't ring early", d.Note?.Title != "Pasta timer"); await Until(() => d.Note?.Title == "Pasta timer", 6); Is("rings", $"{d.Note?.Title}: {d.Note?.Text}", "Pasta timer: Time’s up!"); d.PressNote(); Is("stops", d.Note == null && !t.HasRung); Is("nothing's left", t.Items.Count == 0 && !File.Exists(saved));
        await Say("Set a timer for 20 minutes."); Is("another one", t.Items.Count == 1); var left = await Say("How much time is left?"); Is("says how much is left", (left as Result.Answer)?.What.Contains("19:5") == true || (left as Result.Answer)?.What.Contains("20:00") == true, left?.ToString() ?? "nil"); await Say("Stop the timer."); Is("stops it", t.Items.Count == 0);
        await Say("Remind me to call Mom in 2 seconds."); if (t.Items.Count == 0) t.Add("Call Mom", DateTime.Now.AddSeconds(2), true); await Until(() => d.Note?.Title == "Reminder", 6); Is("reminds", d.Note?.Text ?? "nil", "Call Mom"); d.PressNote();
        await Say("Remind me to pack tomorrow at 8 AM."); Is("a reminder for tomorrow", t.Items is [{ IsReminder: true } r] && r.Date.Date == DateTime.Today.AddDays(1) && r.Date.Hour == 8, t.Items.Select(i => $"{i.Label} {i.Date:g}").Joined(", ")); foreach (var i in t.Items.ToList()) t.Remove(i.Id);
    }

    // MARK: Real sound

    /// Plays out of the PC's speakers. On the test computer a pretend cable leads from there into the microphone.
    private static NAudio.Wave.WaveOut Speak(string name) { var o = new NAudio.Wave.WaveOut(); o.Init(new NAudio.Wave.WaveFileReader(Wav(name))); o.Play(); return o; }

    private static async Task MicWorks() {
        var all = AudioDevices.Inputs(); Is("finds the microphone", all.Count > 0, all.Select(a => a.Name).Joined(", ")); Is("it's allowed", AudioDevices.IsAllowed); Is("knows the volume", Music.Volume != null, Music.Volume?.ToString() ?? "nil"); Console.WriteLine($"   headphones: {AudioDevices.WearsHeadphones}, in a call: {AudioDevices.IsInCall}");
        Music.Volume = 1; var m = new Microphone(); await m.Start(""); await Task.Delay(300); m.Take(); using (Speak("meet")) { float most = 0; List<float> heard = []; for (int i = 0; i < 40; i++) { await Task.Delay(100); heard.AddRange(m.Take()); most = Math.Max(most, m.Level); } Is("hears something", most > 0.3, $"{most:0.00}, {heard.Count / 16000.0:0.0} s"); Is("at the right speed", heard.Count is > 56000 and < 72000, heard.Count.ToString()); var text = await SpeechEngine.Shared.Transcribe([.. heard]); Is("and clearly", Phrase.Bare(text).Contains("thursday"), text); }
        Is("isn't a call when it's us", !AudioDevices.IsInCall); m.Stop(); await Task.Delay(400); m.Take(); await Task.Delay(300); Is("stops listening", m.Take().Length == 0);
        await m.Start(all[0].Id); await Task.Delay(600); Is("a chosen microphone", m.Take().Length > 3000); m.Stop(); await m.Start("gone"); await Task.Delay(600); Is("one that's gone", m.Take().Length > 3000); m.Stop(); await Task.Delay(300);
        for (int i = 0; i < 12; i++) { _ = m.Start(""); await Task.Delay(i * 9); m.Stop(); } await m.Start(""); await Task.Delay(700); Is("quick taps don't break it", m.Take().Length > 3000); m.Stop(); await Task.Delay(300);
        await m.Start(""); await Task.Delay(300); m.Take(); foreach (var k in Enum.GetValues<Chime.Kind>()) { float most = 0; Chime.Play(k, Sounds.Marble, 1); for (int i = 0; i < 12; i++) { await Task.Delay(50); most = Math.Max(most, m.Level); } Is($"plays the {k} sound", most > 0.15, $"{most:0.00}"); await Task.Delay(700); } m.Stop();
        // All of it, the way a person would: sound on, music muted, keys held, words in Notepad.
        Keys.CountsMadeUp = true; Keys.Hold.Forget(); Keys.End(); await Task.Delay(100); Settings.Shared.Change(c => { c.Sounds = Sounds.Marble; c.MutesPc = false; c.DidSetup = true; c.PausesMusic = false; }); Keys.Rewire();
        Process.Start(new ProcessStartInfo("notepad.exe") { UseShellExecute = true }); await Until(() => Ui.Front?.Exe == "notepad", 15); await Task.Delay(1200);
        Real(ctrl, true); Real(win, true); await Until(() => Dictation.Shared.State == Dictation.Phase.Listening, 3); await Task.Delay(900); using (Speak("meet")) await Task.Delay(3300); Real(win, false); Real(ctrl, false);
        await Until(() => Dictation.Shared.State is Dictation.Phase.Idle or Dictation.Phase.Error, 40); await Task.Delay(300); var typed = await (Dictation.Shared.Field?.CurrentText() ?? Task.FromResult<string?>(null)) ?? "nil"; Is("real talking gets typed", Phrase.Bare(typed).Contains("thursday"), typed + " " + Dictation.Shared.Note?.Text);
        Settings.Shared.Change(c => c.MutesPc = true); Real(ctrl, true); Real(win, true); await Task.Delay(400); Is("the start sound isn't cut off", !Music.IsMuted); await Task.Delay(1600); Is("mutes while listening", Music.IsMuted, $"headphones: {AudioDevices.WearsHeadphones}, call: {AudioDevices.IsInCall}"); Real(win, false); Real(ctrl, false); await Until(() => !Music.IsMuted, 5); Is("and unmutes", !Music.IsMuted);
        await Until(() => !Dictation.Shared.IsActive, 10); foreach (var x in Process.GetProcessesByName("notepad")) try { x.Kill(); } catch { }
    }

    private static async Task MusicWorks() {
        await Music.Begin(); var page = Path.Combine(Path.GetTempPath(), "imutter-song.html"); File.WriteAllText(page, $"<!doctype html><title>Song</title><audio src=\"{new Uri(Path.GetFullPath(Wav("song"))).AbsoluteUri}\" autoplay loop controls></audio>");
        Process.Start(new ProcessStartInfo("msedge.exe", $"--no-first-run --no-default-browser-check --autoplay-policy=no-user-gesture-required --user-data-dir=\"{Path.Combine(Path.GetTempPath(), "imutter-edge-2")}\" \"{new Uri(page).AbsoluteUri}\"") { UseShellExecute = true });
        var g = await Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager.RequestAsync(); string Now() { try { return g.GetSessions().FirstOrDefault()?.GetPlaybackInfo()?.PlaybackStatus.ToString() ?? "nothing"; } catch (Exception e) { return e.Message; } }
        await Until(() => Now() == "Playing", 40); Is("something's playing", Now(), "Playing"); var from = DateTime.Now; await Until(() => Music.IsAround, 8); Console.WriteLine($"   noticing took {(DateTime.Now - from).TotalSeconds:0.00} s"); Is("notices music", Music.IsAround); Is("knows it's in a browser", Music.IsVideo);
        Music.Pause(); await Until(() => Now() == "Paused", 4); Is("pauses it to listen", Now(), "Paused"); Music.Resume(); await Until(() => Now() == "Playing", 4); Is("and goes on", Now(), "Playing");
        Is("pause", await Music.Do(Media.Pause) is Result.Done); await Until(() => Now() == "Paused", 4); Is("it's paused", Now(), "Paused"); Music.Pause(); Music.Resume(); await Task.Delay(700); Is("and stays paused", Now(), "Paused");
        Is("play", await Music.Do(Media.Play) is Result.Done); await Until(() => Now() == "Playing", 4); Is("it plays", Now(), "Playing"); Music.Volume = 0.5; await Music.Do(Media.Louder); Is("louder", Math.Abs((Music.Volume ?? 0) - 0.62) < 0.02, Music.Volume?.ToString() ?? "nil");
        foreach (var x in Process.GetProcessesByName("msedge")) try { x.Kill(); } catch { }
    }

    /// The longest the window was stuck while something ran.
    private static async Task<double> Stuck(Func<Task> what) {
        double most = 0; bool isOver = false;
        var watch = Task.Run(async () => { while (!isOver) { var from = Stopwatch.StartNew(); await Main.Thread.InvokeAsync(() => { }, DispatcherPriority.Input); most = Math.Max(most, from.Elapsed.TotalSeconds); await Task.Delay(20); } });
        await what(); isOver = true; await watch; return most;
    }

    /// Videos that go on for hours.
    private static async Task LongWorks() {
        // Four hours of words, in the same pieces they'd come in.
        const string piece = " So we talked about the whales for a while, and then somebody asked if anyone had brought lunch. Nobody had, which was a problem, because it was already two."; int pieces = 960; string all = string.Concat(Enumerable.Repeat(piece, pieces));
        var t = Transcriber.Shared; t.Clear(); SettingsWindow.Show("transcribe"); await Task.Delay(800); var done = new TaskCompletionSource(); t.Start("A long one", async _ => await done.Task); t.Pretend(all[..piece.Length], 0.01); await Task.Delay(500);
        double begin = await Stuck(async () => { for (int i = 2; i < 30; i++) { t.Pretend(all[..(piece.Length * i)], i / 960.0); await Task.Delay(60); } });
        var from = DateTime.Now; double most = await Stuck(async () => { t.Pretend(all[..(piece.Length * 900)], 0.9); await Task.Delay(300); }); Console.WriteLine($"   stuck for {begin:0.00} s at first, {most:0.00} s while a lot comes in at once");
        most = await Stuck(async () => { for (int i = 901; i <= pieces; i++) { t.Pretend(all[..(piece.Length * i)], i / 960.0); await Task.Delay(60); } }); Is("hours of words don't get it stuck", most < 0.4, $"{most:0.00} s"); done.SetResult(); t.Stop(); await Task.Delay(1500); t.Clear();
        // How it was before.
        var box = new System.Windows.Controls.TextBox { TextWrapping = System.Windows.TextWrapping.Wrap, Height = 380, Width = 500 }; var w = new System.Windows.Window { Content = box, Width = 560, Height = 460 }; w.Show(); box.Text = all[..(piece.Length * 900)]; await Task.Delay(1500);
        double old = await Stuck(async () => { for (int i = 901; i <= 912; i++) { box.Text = all[..(piece.Length * i)]; box.ScrollToEnd(); await Task.Delay(60); } }); Console.WriteLine($"   the old way: {old:0.00} s"); w.Close();
        // A real file, made the way YouTube makes its sound.
        var file = Path.Combine(Environment.GetEnvironmentVariable("IMUTTER_SOUNDS")!, "long.m4a"); if (!File.Exists(file)) { Is("has a long file", false); return; }
        using (var s = Transcriber.Sound.Open(file)) { from = DateTime.Now; double heard = 0; await foreach (var p in s.Parts(default)) heard += p.Length / 16000.0; Is("reads a whole three-hour file", Math.Abs(heard - 10800) < 5, $"{heard:0} s, says {s.Seconds:0} s, took {(DateTime.Now - from).TotalSeconds:0} s"); Is("knows how long it is", Math.Abs(s.Seconds - 10800) < 5, $"{s.Seconds:0}"); }
        long before = Process.GetCurrentProcess().PrivateMemorySize64; t.ShowFile(file); await Until(() => !t.IsWorking || t.Progress > 0.03, 100); long after = Process.GetCurrentProcess().PrivateMemorySize64; Is("hears a long file", t.IsWorking && t.Words.Length > 500 && t.Progress > 0.03, $"{t.State} {t.Why} {t.Progress:0.000} {t.Words.Length}"); Console.WriteLine($"   memory: {before >> 20} MB before, {after >> 20} MB after {t.Progress * 180:0} minutes"); t.Stop(); t.Clear(); SettingsWindow.Close();
    }

    private static async Task RemoveWorks() {
        var d = Downloads.Shared; var real = Paths.Speech; var copy = Paths.Make(Path.Combine(Path.GetTempPath(), "imutter-speech-copy")); foreach (var f in SpeechEngine.Files) File.Copy(Path.Combine(real, f), Path.Combine(copy, f), true);
        await SpeechEngine.Shared.Unload(); Environment.SetEnvironmentVariable("IMUTTER_SPEECH", copy);
        try {
            Is("the copy is what's used", Paths.Speech, copy); await SpeechEngine.Shared.Load(); File.WriteAllBytes(Paths.Gemma, new byte[2_000_000]); File.WriteAllBytes(Paths.Gemma + ".part", new byte[1000]); Is("knows how big they are", Downloads.Space > 600_000_000, Downloads.Space.ToString());
            await d.RemoveLanguage(); Is("removes one", !File.Exists(Paths.Gemma) && !File.Exists(Paths.Gemma + ".part") && d.Language.Kind == Downloads.Kind.Missing); Is("keeps the other", SpeechEngine.IsDownloaded);
            await d.RemoveAll(); Is("removes all of them, even while one's loaded", !SpeechEngine.IsDownloaded && Downloads.Space == 0 && d.Speech.Kind == Downloads.Kind.Missing, $"{Downloads.Space} {d.Speech.Kind}");
            Dictation.Shared.Start(); Is("says so when you talk", Dictation.Shared.Note?.Text.Contains("isn’t downloaded") == true, Dictation.Shared.Note?.Text ?? "nil"); Dictation.Shared.PressNote();
        } finally { Environment.SetEnvironmentVariable("IMUTTER_SPEECH", real); }
        Is("the real one is still there", SpeechEngine.IsDownloaded);
    }
}
