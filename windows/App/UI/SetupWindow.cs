using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using static iMutter.Kit;
using static iMutter.Parts;
namespace iMutter;

/// The first-launch guide. Also shown with only one page when something's missing.
static class SetupWindow {
    public enum Step { Hello, Update, Permissions, Models, Timing, Cleanup, Edits, Style, Shorthand, Sounds, Music, Bubble, Sending, Orders, Privacy, Login, Practice, Click, Find, Done, News, Catching }
    /// What to show people who update, by the version it came in. New people get the whole setup instead. The first Windows version has everything already.
    public static readonly (string Version, Step[] Steps)[] News = [];
    private static AppWindow? window;
    public static Step Now;
    public static bool IsOpen => window?.IsVisible == true;
    public static bool WantsPreview => IsOpen && Now is Step.Bubble or Step.Click;
    /// For the page that teaches clicking the black shape.
    public static Action? OnClickedShape;
    public static void ClickedShape() { if (Now == Step.Click) OnClickedShape?.Invoke(); else window?.Front(); }

    /// A short tour of what's new, once, for someone who just updated. False if there's nothing they haven't seen.
    public static bool ShowNews() {
        var c = Settings.Shared.Choices; var fresh = News.Where(n => Updates.Compare(c.SeenVersion, n.Version) < 0).SelectMany(n => n.Steps).ToList();
        if (!c.DidSetup || fresh.Count == 0) return false;
        Open(new([Step.News, .. fresh.Where(s => (s != Step.Click || c.ShowsBubble) && (s != Step.Login || !LoginItem.IsOn))], true), "What’s new in iMutter"); return true;
    }
    public static void Show(bool onlyMissing = false) {
        if (window != null) { window.Front(); return; }
        if (!onlyMissing) Updates.Shared.Check(true);
        Open(onlyMissing ? new([AudioDevices.IsAllowed ? Step.Models : Step.Permissions], false, true) : new(null, false), "Set up iMutter");
    }
    private static void Open(SetupView view, string title) {
        view.Close = () => window?.Close(); window = new AppWindow(title, 960, 640, view, false);
        window.Closed += (_, _) => { if (view.IsTour) Settings.Shared.Change(c => c.SeenVersion = Updates.Version); window = null; view.End(); Overlay.IsPreviewing = false; };
        window.Front();
    }
}

sealed class SetupView : Grid {
    private readonly SetupWindow.Step[]? only; private readonly bool onlyMissing; public readonly bool IsTour; public Action Close = () => { };
    private SetupWindow.Step step; private string style = "Texting"; private readonly PracticeModel practice = new(); private readonly ContentControl stage = new() { Focusable = false };
    public SetupView(SetupWindow.Step[]? only, bool isTour, bool onlyMissing = false) { (this.only, IsTour, this.onlyMissing) = (only, isTour, onlyMissing); step = only?[0] ?? SetupWindow.Step.Hello; Fill(false); }
    public void End() => practice.End();

    private List<SetupWindow.Step> Steps => only != null ? [.. only] : [.. Enum.GetValues<SetupWindow.Step>().Where(s => s is not (SetupWindow.Step.News or SetupWindow.Step.Catching)).Where(s => s == step || ((s != SetupWindow.Step.Models || !Downloads.Shared.IsReady) && (s != SetupWindow.Step.Update || Updates.Shared.Found != null) && (s != SetupWindow.Step.Click || C.ShowsBubble)))];
    private void Go(int by) { var all = Steps; int at = all.IndexOf(step); if (at < 0 || at + by < 0 || at + by >= all.Count) return; step = all[at + by]; Fill(by < 0); }
    public void Show(SetupWindow.Step s) { step = s; Fill(false); }

    private void Fill(bool goesBack) {
        SetupWindow.Now = step; practice.End(); if (step == SetupWindow.Step.Practice) practice.Begin(); SetupWindow.OnClickedShape = null; Tray.OnOpen = null;
        Children.Clear(); ColumnDefinitions.Clear();
        if (step == SetupWindow.Step.Hello) Children.Add(Full(new QuoteShow(Scenes.Hello, 54), 350, "You mutter, it gets typed!", T($"Hold {C.TalkKey.Words} in any app and talk. iMutter types it when you pause, and fixes it when you change your mind.", 16.5, Theme.Faint, align: TextAlignment.Center, line: 25), "Get started", () => Go(1)));
        else if (step == SetupWindow.Step.News) Children.Add(Full(new AssistantStage(true, true), 330, "iMutter got an update!", T($"You have {Updates.Version} now. Want a quick look at what’s new?", 16.5, Theme.Deep, align: TextAlignment.Center), "Show me", () => Go(1), Words("Skip", () => Close())));
        else if (step == SetupWindow.Step.Done) Children.Add(Full(new QuoteShow(Scenes.Done, 58), 330, "You’re all set! Enjoy iMutter.", V(10, H(8, T("Hold", 16.5, Theme.Deep), KeyCaps(C.TalkKey.Labels), T("anywhere to start.", 16.5, Theme.Deep)).Put(Center), T("Settings is under the little black shape by your clock.", 14.5, Theme.Fade(Theme.Deep, 0.8), align: TextAlignment.Center)), "Open Settings", () => { Set(c => { c.DidSetup = true; c.SeenVersion = Updates.Version; }); Close(); SettingsWindow.Show("General"); }));
        else {
            ColumnDefinitions.Add(new() { Width = new(470) }); ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
            var left = new DockPanel(); var foot = Footer(); DockPanel.SetDock(foot, Dock.Bottom); left.Children.Add(foot); var page = Page(); page.Margin = new(40, 58, 40, 20); page.Enters(goesBack ? -26 : 26, 0, 0.45); left.Children.Add(new Scroller { Content = page }); Children.Add(left);
            (stage.Parent as Panel)?.Children.Remove(stage); stage.Content = null; Restage(); var right = Z(stage).At(0, 40, 12, 12); right.Background = Theme.Scene; Round(right, 20); SetColumn(right, 1); Children.Add(right);
        }
        Overlay.IsPreviewing = SetupWindow.IsOpen && SetupWindow.WantsPreview;
    }
    private void Restage() { var s = Stage(); if (s is FrameworkElement f) f.Enters(0, 0, 0.35); stage.Content = s; stage.HorizontalContentAlignment = HorizontalAlignment.Stretch; stage.VerticalContentAlignment = VerticalAlignment.Stretch; }

    private static UIElement Full(UIElement show, double tall, string title, FrameworkElement about, string button, Action act, UIElement? more = null) {
        about.MaxWidth = 500; var under = V(13, B(title, 46, Heavy, Theme.Deep, TextAlignment.Center), about.Put(Center), Big(button, act, true).Put(Center).At(0, 12), more is FrameworkElement m ? m.Put(Center) : null).Enters(0, 18, 0.9, 0.5);
        var g = Z(V(0, Box(show).Sized(tall: tall), under)); g.Background = Theme.Scene; return g;
    }

    private UIElement Footer() => Box(new Live(() => {
        var u = Updates.Shared; var all = Steps; int at = Math.Max(0, all.IndexOf(step)); var line = Bar((double)at / Math.Max(1, all.Count - 1), tall: 4).Named($"Step {at} of {all.Count - 1}"); bool isLast = only != null && step == only[^1];
        if (onlyMissing) return Big("Done", () => Close(), true).Put(Kit.Right);
        UIElement next = step == SetupWindow.Step.Update ? H(12, Words("Skip", () => Go(1)), Big(u.IsBusy ? "Updating…" : u.Failed ? "Try again" : "Update", u.Install, true, !u.IsBusy))
            : H(12, only == null && step >= SetupWindow.Step.Timing && step < SetupWindow.Step.Practice ? Words("Keep the rest as is", () => { step = SetupWindow.Step.Practice; Fill(false); }) : null, Big(step == SetupWindow.Step.Find ? "Finish" : isLast ? "Done" : "Continue", () => { if (isLast) Close(); else Go(1); }, true));
        return V(18, line, Ends(Quiet("Back", () => Go(-1), false, isOn: !(step == SetupWindow.Step.Update && u.IsBusy)).Put(Kit.Left), next));
    }, () => (Updates.Shared.IsBusy, Updates.Shared.Failed, Steps.Count)), null, 0, new(40, 12, 40, 30));

    private static UIElement Heading(string title, string about) => V(9, B(title, 33), T(about, 15, Theme.Faint, line: 22)).At(0, 0, 0, 24);
    private static UIElement Tip(string icon, string text, Brush? color = null) => Starts(I(icon, 14, color ?? Theme.Faint), T(text, 13, color ?? Theme.Faint), 9);
    private UIElement Option(params (string, string, string, Func<bool>, Action)[] all) => Options([.. all.Select(o => (o.Item1, o.Item2, o.Item3, o.Item4, (Action)(() => { bool had = o.Item4(); o.Item5(); if (!had) Restage(); })))]);
    private UIElement Watched(UIElement e, Func<object?> key) { var l = new Live(() => { return null; }); var last = key(); Action look = () => Main.Post(() => { var k = key(); if (!Equals(k, last)) { last = k; Restage(); } }); l.Loaded += (_, _) => Settings.Shared.Changed += look; l.Unloaded += (_, _) => Settings.Shared.Changed -= look; return V(0, e, l); }

    private FrameworkElement Page() {
        UIElement?[] all = step switch {
            SetupWindow.Step.Update => [Heading("There’s a newer iMutter", "Get it now, before you set everything up. iMutter closes for a second, then opens again."), Card("", Row("You have", "", T(Updates.Version, 14, Theme.Faint)), Row("Newest", "", T(Updates.Shared.Found?.Version ?? Updates.Version, 14, null, Semi))), Live(() => Updates.Shared.IsBusy ? T(Updates.Shared.Message, 14, Theme.Faint) : Updates.Shared.Failed ? Ends(T(Updates.Shared.Message, 14, Theme.Warn), Quiet("Open GitHub", Updates.Shared.OpenPage)) : null, () => (Updates.Shared.IsBusy, Updates.Shared.Failed, Updates.Shared.Message)).At(0, 18)],
            SetupWindow.Step.Permissions => [Pages.Ticking(() => AudioDevices.IsAllowed, ok => V(0, Heading(ok ? "Can it hear you?" : "Let it hear you", ok ? "Say anything! If the bars move, you’re good. If not, pick another microphone." : "Windows has the microphone turned off for apps. Turn on “Let desktop apps access your microphone”, then come back."), ok ? null : Card("", Row("Microphone", "To hear you. Sound never leaves this PC.", Quiet("Open settings", () => Shell.Open("ms-settings:privacy-microphone"))))).At(0, 0, 0, 14)), Card("", MicrophonePick()), Tip("\uE72E", "What it hears never leaves this PC.").At2(0, 16)],
            SetupWindow.Step.Models => [Heading("Give it a brain", "iMutter thinks on your PC, so it needs one big download. You can keep going while it runs."), Card("", Row("Listening", "Parakeet, about 660 MB", Status(d => d.Speech, Downloads.Shared.GetSpeech, Downloads.Shared.CancelSpeech)), Row("Understanding", "Gemma 4, 5.2 GB", Status(d => d.Language, Downloads.Shared.GetLanguage, Downloads.Shared.CancelLanguage))),
                V(10, Tip("\uE950", "Uses about 5 GB of memory while you talk, then gives it back."), LanguageModel.IsSmallPc ? Tip("\uE7BA", "Your PC has 8 GB of memory, so other apps may slow down while you talk. iMutter will free its memory after 1 minute instead of 10.", Theme.Ink) : null).At(0, 14),
                Live(() => { var d = Downloads.Shared; return d.CanStart ? Big(d.IsDownloading || d.Speech.Kind == Downloads.Kind.Ready || d.Language.Kind == Downloads.Kind.Ready ? "Download the rest" : "Download both", d.GetAll).Put(Kit.Left).At(0, 16) : null; }, () => (Downloads.Shared.Speech.Kind, Downloads.Shared.Language.Kind))],
            SetupWindow.Step.Timing => [Heading("When should words show up?", "Both ways fix what you say. This only changes when you see it."), Option(("\uE73E", "Once it’s sure", "Clean text lands whenever you pause.", () => C.ThinkOutLoud, () => Set(c => c.ThinkOutLoud = true)), ("\uE8D2", "While I talk", "Words land as you say them, then get fixed.", () => !C.ThinkOutLoud, () => Set(c => c.ThinkOutLoud = false)))],
            SetupWindow.Step.Cleanup => [Heading("What about your ums?", "Words like um, uh, like and you know."), Option(("", "Remove them", "Cleaner sentences.", () => C.Fillers == Fillers.Remove, () => Set(c => c.Fillers = Fillers.Remove)), ("", "Keep a few", "Drops um and uh, keeps the ones that sound like you.", () => C.Fillers == Fillers.Few, () => Set(c => c.Fillers = Fillers.Few)), ("", "Keep them all", "Every last um.", () => C.Fillers == Fillers.All, () => Set(c => c.Fillers = Fillers.All))), Box(Card("", Switch("Make paragraphs", C.MakesParagraphs, on => Set(c => c.MakesParagraphs = on), "Breaks up long dictations where the subject changes."))).At(0, 14)],
            SetupWindow.Step.Edits => [Heading("Change it by talking", "Say “scratch that” or “change red to blue” and it happens. You can also select text and say what to do with it."), Watched(Card("", Switch("Edit with my voice", C.VoiceEdits, on => Set(c => c.VoiceEdits = on)), Switch("Learn names I fix", C.LearnsFromFixes, on => Set(c => c.LearnsFromFixes = on), "Correct a name once and iMutter remembers it.")), () => C.VoiceEdits)],
            SetupWindow.Step.Style => [Heading("How do you type?", "Retype the sentence the way you’d really send it. iMutter copies your capitals and punctuation in each kind of app."), Watched(StyleQuiz(() => style, s => { style = s; Restage(); }, true), () => C.Styles.First(s => s.Name == style).Example)],
            SetupWindow.Step.Shorthand => [Heading("Any shortcuts?", "Tap the ones you use when texting. If you fix one later, iMutter learns it."), Watched(Shorthand(() => C.Styles.First(s => s.Name == "Texting")), () => StyleOf("Texting").Apply(Swears, [], true))],
            SetupWindow.Step.Sounds => [Heading("Pick your sound", "Plays when iMutter starts and stops listening. Click one to hear it."), SoundPicker()],
            SetupWindow.Step.Music => [Heading("Quiet while you talk?", "If a song or video is playing out loud, iMutter can hear it too."), Watched(MusicCard(), () => C.MutesPc || C.PausesMusic)],
            SetupWindow.Step.Bubble => [Heading("See it listening", "That’s the real one, on the side of your screen. It slides out while you talk, with your words in it, then gets out of the way."), Card("", Switch("Show it while I talk", C.ShowsBubble, on => Set(c => c.ShowsBubble = on)), SizeRow(), SidePick())],
            SetupWindow.Step.Sending => [Heading("Say “send it”", "End with that, “enter” or “press enter”, and the message goes out hands-free. “Did you send it?” still gets typed."), Watched(SendItCard(""), () => (C.SendIt, C.PressesEnter))],
            SetupWindow.Step.Orders => [Heading("Want an assistant too?", "It can open things, search, do math, set timers and reminders, and pick the next song. Just say it. If you didn’t mean it, say “no no, type it”."), Option(("", "Yes, help me out", "Does things when that’s all you say. In the middle of a sentence, they’re just words.", () => C.DoesOrders, () => Set(c => c.DoesOrders = true)), ("", "No, just type", "iMutter only types what you say. You can turn this on later in Settings.", () => !C.DoesOrders, () => Set(c => c.DoesOrders = false)))],
            SetupWindow.Step.Privacy => [Heading("It stays with you", "What you say stays on this PC, unless you ask it to search for something. Choose what iMutter keeps here."), Card("", Pick("Remember what I said", "So you can copy it again from iMutter’s menu.", C.History, Keeps, v => Set(c => c.History = v)), Pick("Free up memory", "Gives back about 5 GB when you’re not talking. The next use takes a moment longer.", C.UnloadMinutes, UnloadTimes, v => Set(c => c.UnloadMinutes = v)))],
            SetupWindow.Step.Login => [Heading("Open when your PC starts?", "Then it’s always ready when you want to talk. It just waits by your clock."), Option(("", "Yes, open it for me", "You never have to think about it.", () => LoginItem.IsOn, () => LoginItem.Set(true)), ("", "No, I’ll open it myself", "You can change this later in Settings.", () => !LoginItem.IsOn, () => LoginItem.Set(false)))],
            SetupWindow.Step.Practice => [Heading("Your turn", $"Hold {C.TalkKey.Words}, read the line out loud, then let go."), KeysCard("", true), practice.List().At2(0, 18)],
            SetupWindow.Step.Click => [Heading("It’s a button too", "When the black shape is out, put your mouse on it. Click it, and iMutter opens. You can also drag a recording, a video or a link over there, and it writes down what’s said."), Lesson("Try it now", "The real one is on the side of your screen. Click it!", "You got it!", "Next time, that opens Settings.", "\uE8B0", a => SetupWindow.OnClickedShape = a)],
            SetupWindow.Step.Catching => [Heading("It’ll listen to videos for you", "Drag a recording, a video or a link to where the black shape comes out. You get everything they say as text."), Card("", Row("Watching something?", "Push your mouse against that side of your screen, and click “Transcribe this video”."), Row("Got a link?", "You can paste it too. It’s in iMutter’s menu, under “Transcribe a file or link…”."))],
            _ => [Heading("Where did it go?", "iMutter hides by your clock, at the bottom of your screen. Click the little black shape, then Settings, to change anything."), Lesson("Try it now", "Click the real one at the bottom of your screen.", "You found it!", "It’s always there while iMutter is on.", "\uE8B0", a => Tray.OnOpen = a), Box(null).Sized(tall: 10), Note("\uE70E", "Can’t see it?", "Click the little arrow by your clock. Drag the black shape out of there, and it stays."), Box(null).Sized(tall: 10), Note("\uE8A7", "Still nothing?", "Open iMutter again from the Start menu, and Settings pops up.")],
        };
        return V(0, all);
    }
    private static WritingStyle StyleOf(string name) => C.Styles.First(s => s.Name == name);
    private const string Swears = "I don’t know, to be honest. I’m on my way though, because what the f*** is this traffic right now";
    private static UIElement Note(string icon, string title, string about, bool done = false) => Box(Starts(Box(I(done ? "\uE73E" : icon, 16, done ? Theme.Paper : Theme.Ink), done ? Theme.Ink : Theme.MarkFill, 11).Sized(40, 40), V(1, T(title, 15, null, Semi), T(about, 13, Theme.Faint))), Theme.Card, 14, new(15));
    /// Something to try on the real thing.
    private static UIElement Lesson(string title, string about, string done, string doneAbout, string icon, Action<Action> wait) { var g = new Grid(); g.Children.Add(Note(icon, title, about)); wait(() => { g.Children.Clear(); g.Children.Add(((FrameworkElement)Note(icon, done, doneAbout, true)).Enters(0, 0, 0.3)); }); return g; }

    private UIElement? Stage() {
        static UIElement Show(Example[] e, bool follows = true) => new SpokenShow(e, follows, 21, 23, true).At(34, 34, 34, 34);
        return step switch {
            SetupWindow.Step.Update => new QuoteShow(Scenes.Hello, 48), SetupWindow.Step.Permissions => new HearStage(), SetupWindow.Step.Models => new QuoteShow(Scenes.Models, 48), SetupWindow.Step.Timing => Show(Scenes.Live, !C.ThinkOutLoud), SetupWindow.Step.Cleanup => Show(Scenes.Ums(C.Fillers)), SetupWindow.Step.Edits => Show(Scenes.Editing(C.VoiceEdits)),
            SetupWindow.Step.Style => StyleStage.Make(StyleOf(style)), SetupWindow.Step.Shorthand => StyleStage.Make(StyleOf("Texting"), "you still coming??", Swears), SetupWindow.Step.Sounds => SoundStage.Make(130), SetupWindow.Step.Music => MusicStage.Make(C.MutesPc || C.PausesMusic),
            SetupWindow.Step.Bubble => Box(DesktopStage.Make()).Sized(tall: 300).Put(HorizontalAlignment.Stretch, Mid).At(28, 0, 28, 0), SetupWindow.Step.Sending => new SendStage(C.PressesEnter || C.SendIt, C.SendIt || !C.PressesEnter ? "send it" : "press enter"), SetupWindow.Step.Orders => new AssistantStage(C.DoesOrders), SetupWindow.Step.Privacy => new QuoteShow(Scenes.Privacy, 48),
            SetupWindow.Step.Login => new LoginStage(LoginItem.IsOn), SetupWindow.Step.Practice => practice.Stage(), SetupWindow.Step.Click => new ClickStage(), SetupWindow.Step.Catching => new CatchStage(), SetupWindow.Step.Find => new FindStage(), _ => null };
    }
}
static class SetupBits { public static UIElement At2(this UIElement e, double left, double top) { ((FrameworkElement)e).Margin = new(left, top, 0, 0); return e; } }

/// The black shape, moving with the person's real voice.
sealed class HearStage : Grid {
    private readonly Microphone microphone = new(); private readonly TextBlock text = B("Say something!", 30, Heavy, Theme.Deep, TextAlignment.Center); private string using1 = ""; private bool isOn;
    public HearStage() {
        var edge = new EdgeCard { IsOn = true, Big = 2, Size = 44, Top = 50, Level = () => microphone.Level }; Children.Add(edge); Children.Add(text.Put(HorizontalAlignment.Stretch, Mid).At(40, 150, 40, 0)); bool heard = false;
        var t = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(120) }; t.Tick += (_, _) => { microphone.Take(); if (using1 != C.Microphone) Start(); if (!heard && microphone.Level > 0.35) { heard = true; text.Text = "I can hear you!"; text.Enters(0, 6, 0.3); } };
        Loaded += (_, _) => { isOn = true; Start(); t.Start(); }; Unloaded += (_, _) => { isOn = false; t.Stop(); microphone.Stop(); };
    }
    private async void Start() { using1 = C.Microphone; try { microphone.Stop(); await Task.Delay(150); await microphone.Start(using1); if (!isOn) microphone.Stop(); else if (text.Text != "I can hear you!") text.Text = "Say something!"; } catch { text.Text = "No microphone yet. Plug one in, or pick another."; } }
}

/// Trying it out on lines to read.
sealed class PracticeModel {
    private static readonly (string Title, string Line, string Icon)[] tries = [("Say something", "I think we should get pizza tonight.", "\uE8BD"), ("Change your mind", "Let’s meet Tuesday, wait, I meant Thursday.", "\uE72C"), ("Add an emoji", "That was so good, fire emoji.", "\uE76E")];
    private int at; private string text = ""; private readonly HashSet<int> finished = []; private event Action? Changed;
    public void Begin() => Dictation.Shared.Catcher = (words, isFinal) => { text = words; if (isFinal && words != "") finished.Add(at); Changed?.Invoke(); };
    public void End() { Dictation.Shared.Catcher = null; Changed = null; }
    public UIElement List() {
        var g = new Stack { Gap = 7 }; var note = new Live(() => {
            var d = Downloads.Shared; var s = !d.IsReady ? d.IsDownloading ? "The models are still downloading, so this won’t work yet." : "The models aren’t downloaded yet, so this won’t work. Go back to get them." : !AudioDevices.IsAllowed ? "Allow the microphone first, back at the start." : Dictation.Shared.State == Dictation.Phase.Error ? Dictation.Shared.Note?.Text ?? "" : "";
            return s == "" ? null : Starts(I("\uE946", 13, Theme.Faint), T(s, 13, Theme.Faint), 8).At(0, 14);
        }, () => (Downloads.Shared.IsReady, Downloads.Shared.IsDownloading, Dictation.Shared.State, Dictation.Shared.Note?.Text));
        void Fill() { g.Children.Clear(); for (int i = 0; i < tries.Length; i++) { int me = i; bool on = at == i, done = finished.Contains(i); g.Children.Add(new Tap(Box(Starts(done ? Check(true, 18) : I(tries[i].Icon, 15, on ? Theme.Ink : Theme.Faint).Sized(18), T(tries[i].Title, 14, null, on ? Semi : null), 12), on ? Theme.Card : Brushes.Transparent, 12, new(14, 0, 14, 0)).Sized(tall: 42), () => { at = me; text = ""; Changed?.Invoke(); }, tries[i].Title)); } }
        Changed += Fill; Fill(); return V(0, g, note);
    }
    public UIElement Stage() {
        var line = T("", 23, Theme.Deep, Semi, line: 31); var got = T("", 23, Theme.Deep, Medium, line: 31); var how = T("", 14, Theme.Deep, Medium, align: TextAlignment.Center); var keys = Keycap.Row(C.TalkKey.Labels, 9).Put(Center); keys.Background = Brushes.Transparent; keys.Cursor = Cursors.Hand; keys.Named("Hold to talk");
        keys.MouseLeftButtonDown += (_, _) => { keys.CaptureMouse(); if (!Dictation.Shared.IsActive) Dictation.Shared.Start(); }; keys.MouseLeftButtonUp += (_, _) => { keys.ReleaseMouseCapture(); Dictation.Shared.Stop(); };
        void Fill() {
            var s = Dictation.Shared.State; bool on = s == Dictation.Phase.Listening; line.Text = $"“{tries[at].Line}”"; got.Text = text != "" ? text : on ? "Listening…" : "Your words show up here"; got.Foreground = text != "" ? Theme.Deep : Theme.Fade(Theme.Deep, 0.62);
            foreach (Keycap k in keys.Children) k.Press(on); how.Text = on ? "Let go to finish" : s == Dictation.Phase.Thinking ? "Fixing it up…" : finished.Contains(at) ? "Nice. Try another?" : "Hold to talk";
        }
        Action again = () => Main.Post(Fill); var all = V(22, line, SpokenShow.Paper(got, 130), V(14, keys, how)).Put(HorizontalAlignment.Stretch, Mid).At(34, 34, 34, 34); all.Loaded += (_, _) => Dictation.Shared.Changed += again; all.Unloaded += (_, _) => Dictation.Shared.Changed -= again; Changed += Fill; Fill(); return all;
    }
}
