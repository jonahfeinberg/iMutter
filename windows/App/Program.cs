using System.IO.Pipes;
using System.Windows;
using System.Windows.Threading;
namespace iMutter;

static class Program {
    [STAThread] static int Main(string[] args) {
        int check = Array.IndexOf(args, "--check");
        if (check >= 0) { Paths.IsTesting = true; return Checks.Run(args[(check + 1)..]); }
        int icon = Array.IndexOf(args, "--icon");
        if (icon >= 0) { Art.Save(args[icon + 1]); return 0; }
        // Started again by the one that's closing right now.
        int after = Array.IndexOf(args, "--after");
        if (after >= 0) { try { System.Diagnostics.Process.GetProcessById(int.Parse(args[after + 1])).WaitForExit(8000); } catch { } args = [.. args.Take(after), .. args.Skip(after + 2)]; }
        return iMutter.Main.Run(args);
    }
}

/// The app itself: what starts when, and the thread everything happens on.
static class Main {
    public static Dispatcher Thread = null!;
    public static Application App = null!;
    public static void Post(Action a) => Thread.BeginInvoke(a);
    /// Lets everything that was posted before this happen first.
    public static async Task Settle() => await Thread.InvokeAsync(() => { }, DispatcherPriority.Background);
    /// One of iMutter's own windows is in front.
    public static bool IsFront => Native.PidOf(Native.GetForegroundWindow()) == Environment.ProcessId;
    private const string name = "iMutter-9F1C2A";

    /// Everything the windows and the main thread need, without starting to listen.
    public static void Prepare() {
        Thread = Dispatcher.CurrentDispatcher;
        // The same everywhere, whatever language the PC is in.
        System.Globalization.CultureInfo.DefaultThreadCurrentCulture = System.Globalization.CultureInfo.CurrentCulture = System.Globalization.CultureInfo.DefaultThreadCurrentUICulture = System.Globalization.CultureInfo.CurrentUICulture = System.Globalization.CultureInfo.InvariantCulture;
        SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(Thread));
        App = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        // One thing going wrong shouldn't take the whole app with it.
        App.DispatcherUnhandledException += (_, e) => { Report(e.Exception); e.Handled = true; };
        TaskScheduler.UnobservedTaskException += (_, e) => { Report(e.Exception); e.SetObserved(); };
        AppDomain.CurrentDomain.UnhandledException += (_, e) => { Report(e.ExceptionObject as Exception); Hush.End(); };
        LanguageModel.Tie = Native.Tie;
        Theme.Begin();
    }
    /// What went wrong, for the "problems.txt" a person can send. Never the words they said.
    public static void Report(Exception? e) {
        if (Paths.IsTesting) Console.WriteLine("PROBLEM " + e);
        try { var to = Path.Combine(Paths.Root, "problems.txt"); if (File.Exists(to) && new FileInfo(to).Length > 200_000) File.Delete(to); File.AppendAllText(to, $"{DateTime.Now:s} iMutter {Updates.Version}, {Environment.OSVersion.VersionString}\n{e}\n\n"); } catch { }
    }

    public static int Run(string[] args) {
        using var only = new Mutex(true, name, out bool isFirst);
        if (!isFirst) { Tell(args); return 0; }
        if (args.Contains("--quit")) return 0;
        Prepare();
        Hush.Recover();
        _ = Music.Begin();
        Apps.Refresh();
        Overlay.Begin();
        Tray.Begin();
        Keys.Begin();
        Timers.Shared.Begin();
        History.Shared.Tidy();
        var c = Settings.Shared.Choices;
        if (!c.DidSetup) { SetupWindow.Show(); if (!Paths.IsTesting) LoginItem.Set(true); } else if (SetupWindow.ShowNews()) { } else if (!SpeechEngine.IsDownloaded || !LanguageModel.IsDownloaded || !AudioDevices.IsAllowed) SetupWindow.Show(onlyMissing: true); else if (!args.Contains("--quiet")) Open(args);
        if (SpeechEngine.IsDownloaded) _ = Load();
        Updates.Shared.CheckAtLaunch();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(20) };
        timer.Tick += (_, _) => { SaveMemory(); Updates.Shared.CheckDaily(); if (!Dictation.Shared.IsActive) Apps.Refresh(); };
        timer.Start();
        Listen();
        App.SessionEnding += (_, _) => Clean();
        // The sound output or the clock changing while it sleeps can leave keys looking held.
        Microsoft.Win32.SystemEvents.PowerModeChanged += (_, e) => { if (e.Mode == Microsoft.Win32.PowerModes.Resume) Post(() => { if (Dictation.Shared.IsActive) Dictation.Shared.Cancel(true); Keys.Restart(); }); };
        Microsoft.Win32.SystemEvents.SessionSwitch += (_, e) => Post(() => { if (e.Reason == Microsoft.Win32.SessionSwitchReason.SessionLock && Dictation.Shared.IsActive) Dictation.Shared.Cancel(true); Keys.Forget(); });
        App.Run();
        Clean();
        return 0;
    }
    private static async Task Load() { try { await SpeechEngine.Shared.Load(); } catch (Exception e) { Report(e); } }
    private static void Clean() { Hush.End(); Keys.End(); Tray.End(); LanguageModel.Shared.Unload(); }
    public static void Quit() { Clean(); App.Shutdown(); }
    public static void Restart() { try { System.Diagnostics.Process.Start(Environment.ProcessPath!, ["--after", Environment.ProcessId.ToString()]); } catch (Exception e) { Report(e); return; } Quit(); }

    private static void Open(string[] args) {
        var file = args.FirstOrDefault(a => !a.StartsWith("--", StringComparison.Ordinal) && File.Exists(a));
        if (file != null) Transcriber.Shared.ShowFile(file); else SettingsWindow.Show();
    }
    /// Opening iMutter a second time shows the one that's already running.
    private static void Tell(string[] args) { try { using var p = new NamedPipeClientStream(".", name, PipeDirection.Out); p.Connect(2000); using var w = new StreamWriter(p); w.Write(args.Joined("\n")); } catch { } }
    private static async void Listen() {
        while (true) try {
            using var p = new NamedPipeServerStream(name, PipeDirection.In, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            await p.WaitForConnectionAsync(); using var r = new StreamReader(p); var said = await r.ReadToEndAsync();
            var args = said.Split('\n', StringSplitOptions.RemoveEmptyEntries);
            if (args.Contains("--quit")) { Quit(); return; }
            Open(args);
        } catch { await Task.Delay(500); }
    }

    /// Frees the big model when it hasn't been used, or when the battery is low.
    private static void SaveMemory() {
        var c = Settings.Shared.Choices;
        if (Dictation.Shared.IsActive) return;
        bool low = c.UnloadsOnLowBattery && Native.GetSystemPowerStatus(out var p) && p.Line == 0 && p.Percent <= 20;
        if (low || c.UnloadMinutes > 0) LanguageModel.Shared.UnloadIfIdle(low ? 30 : c.UnloadMinutes * 60);
    }
}
