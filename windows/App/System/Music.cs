using Windows.Media.Control;
namespace iMutter;
using Session = GlobalSystemMediaTransportControlsSession;
using Playing = GlobalSystemMediaTransportControlsSessionPlaybackStatus;

/// Pauses music and video while the person talks, then carries on. Windows knows what's playing in every app that shows up on the volume keys.
static class Music {
    private static GlobalSystemMediaTransportControlsSessionManager? manager;
    private static readonly List<Session> paused = []; private static CancellationTokenSource? resuming; private static bool wantsQuiet;
    private static DateTime touched = DateTime.MinValue; private static string last = "";
    private static readonly string[] apps = ["spotify", "music", "zune", "itunes", "tidal", "deezer", "foobar", "winamp", "musicbee"];

    public static async Task Begin() { try { manager = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync(); } catch { } }

    private static List<Session> All() { try { return manager?.GetSessions().ToList() ?? []; } catch { return []; } }
    private static bool Is(Session s, Playing p) { try { return s.GetPlaybackInfo()?.PlaybackStatus == p; } catch { return false; } }
    private static List<Session> Now() { var on = All().Where(s => Is(s, Playing.Playing)).ToList(); if (on.Count > 0) last = Name(on[0]); return on; }
    private static string Name(Session s) { try { return s.SourceAppUserModelId.Low(); } catch { return ""; } }
    /// The one the person most likely means.
    private static Session? Current() { try { return Now().FirstOrDefault() ?? All().FirstOrDefault(s => Name(s) == last) ?? manager?.GetCurrentSession(); } catch { return null; } }

    public static async void Pause() {
        resuming?.Cancel(); resuming = null; wantsQuiet = true;
        if (paused.Count > 0 || Microphone.Feed != null) return;
        var on = Now();
        if (on.Count == 0 || await Task.Run(() => AudioDevices.WearsHeadphones || AudioDevices.IsInCall) || !wantsQuiet || paused.Count > 0) return;
        foreach (var s in on) try { if (wantsQuiet && await s.TryPauseAsync()) paused.Add(s); } catch { }
        // Only a quick tap, and it was over before the music had stopped.
        if (!wantsQuiet) Resume();
    }
    public static async void Resume() {
        wantsQuiet = false;
        if (paused.Count == 0) return;
        resuming?.Cancel(); var mine = resuming = new();
        try { await Task.Delay(150, mine.Token); } catch { return; }
        List<Session> all = [.. paused]; paused.Clear();
        foreach (var s in all) try { if (Is(s, Playing.Paused)) await s.TryPlayAsync(); } catch { }
    }

    /// Something is playing, was paused for listening, or was changed by voice a little while ago.
    public static bool IsAround => paused.Count > 0 || Now().Count > 0 || (DateTime.Now - touched).TotalMinutes < 30;
    /// What played last was a music app, and not a browser or a video.
    public static bool IsInApp => IsAround && apps.Any(last.Contains);
    public static bool IsVideo => last != "" && !apps.Any(last.Contains);
    /// A new video starts by itself, so there's nothing to start again after listening.
    public static void Moved() { paused.Clear(); touched = DateTime.Now; }

    /// What the person asked for.
    public static async Task<Result> Do(Media m) {
        switch (m) {
            case Media.Pause:
                // It's already quiet, because someone is talking. Now it stays that way.
                if (paused.Count > 0) { paused.Clear(); break; }
                var on = Now();
                if (on.Count == 0) return new Result.Failed("Nothing is playing.");
                foreach (var s in on) await s.TryPauseAsync();
                break;
            case Media.Play:
                // Starts again by itself when the keys are let go.
                if (paused.Count > 0) break;
                if (Current() is { } one && await one.TryPlayAsync()) break;
                Keys.Press(0xB3);
                break;
            case Media.NextVideo or Media.NextEpisode: return await Do(Media.Next);
            case Media.LastVideo or Media.LastEpisode: return await Do(Media.Last);
            case Media.Next or Media.Last:
                var it = paused.FirstOrDefault() ?? Current(); bool worked = false;
                if (it != null) try { worked = m == Media.Next ? await it.TrySkipNextAsync() : await it.TrySkipPreviousAsync(); } catch { }
                if (!worked) Keys.Press(m == Media.Next ? 0xB0 : 0xB1);
                break;
            case Media.Louder or Media.Quieter:
                if (Volume is not double v) return new Result.Failed("The volume can’t be changed.");
                Volume = v = Math.Clamp(v + (m == Media.Louder ? 0.12 : -0.12), 0, 1);
                return new Result.Done($"Volume {Math.Round(v * 100)}%");
            case Media.Mute or Media.Unmute: IsMuted = m == Media.Mute; break;
        }
        touched = DateTime.Now;
        return new Result.Done(m.Name());
    }

    public static double? Volume {
        get { try { using var o = AudioDevices.Output(); return o?.AudioEndpointVolume.MasterVolumeLevelScalar; } catch { return null; } }
        set { try { using var o = AudioDevices.Output(); if (o == null || value == null) return; if (value > 0) o.AudioEndpointVolume.Mute = false; o.AudioEndpointVolume.MasterVolumeLevelScalar = (float)value; } catch { } }
    }
    public static bool IsMuted {
        get { try { using var o = AudioDevices.Output(); return o?.AudioEndpointVolume.Mute ?? false; } catch { return false; } }
        set { try { using var o = AudioDevices.Output(); if (o != null) o.AudioEndpointVolume.Mute = value; } catch { } }
    }
}
