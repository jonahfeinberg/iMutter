namespace iMutter;

/// One round of talking, from pressing the keys to the finished text. Everything here happens on the main thread.
sealed class Dictation {
    public static readonly Dictation Shared = new();
    public enum Phase { Idle, Listening, Thinking, Error }
    public sealed record Notice(string Text, string Title = "", string? Button = null) { public readonly Guid Id = Guid.NewGuid(); }

    private volatile Phase state = Phase.Idle; private Notice? notice; private bool isHandsFree; private string caption = "", heading = "";
    /// Something that shows has changed.
    public event Action? Changed;
    private void Set<T>(ref T it, T to) { if (EqualityComparer<T>.Default.Equals(it, to)) return; it = to; Changed?.Invoke(); }
    public Phase State { get => state; private set { if (state == value) return; state = value; Keys.WatchClicks(value is Phase.Listening or Phase.Thinking || previous != null); Changed?.Invoke(); } }
    public Notice? Note { get => notice; private set => Set(ref notice, value); }
    public bool IsHandsFree { get => isHandsFree; private set => Set(ref isHandsFree, value); }
    /// Words to show under the bubble while talking, and what they're for.
    public string Caption { get => caption; private set => Set(ref caption, value); }
    public string Heading { get => heading; private set => Set(ref heading, value); }
    public float Level => microphone.Level;
    /// Set while the setup guide or a settings page wants the words instead of the app in front.
    public Action<string, bool>? Catcher;
    public Action<List<Spot>> OnShimmer = _ => { };

    private readonly Microphone microphone = new();
    public TypingField? Field { get; private set; }
    private sealed record Before(TypingField Field, string Text, DateTime Date);
    private Before? previous; private LiveListener? listener; private Composer? composer;
    private Task? loop, writer, settling; private CancellationTokenSource? loopStop; private string? target;
    /// How long it's been quiet, and the words that were typed in the last break.
    private double quiet; private string printedFrom = ""; private Around around = new(); private Task? printing;
    /// What was just done instead of typed, in case it wasn't meant.
    private sealed record Did(string Words, TypingField Field, Back Back) { public readonly DateTime Date = DateTime.Now; }
    private Did? did; private Did? Recent => did is { } d && (DateTime.Now - d.Date).TotalSeconds < 30 ? d : null;
    /// When the words last stopped changing.
    private (string Words, DateTime Date)? still; private string obeyedFrom = "";
    /// Doing something while the keys are still held, and whether they were let go meanwhile.
    private bool isObeying, letGo, isLiteral; private Steady steady = new(); private int round;
    private Action? noticeAction; private CancellationTokenSource? hiding, watching; private string? clipboard;
    /// Someone who starts talking again before the last words are done. Their sound is kept until it's their turn.
    private sealed class Next { public bool IsLiteral, IsHandsFree, EndsOnQuiet, IsOver, IsClosed; public List<float> Sound = []; }
    private Next? next;
    /// The keys were only tapped, but there was talking. Then it's over when the talking is.
    private bool endsOnQuiet, microphoneIsOn, checkedEarlier, isCaught; private string? lastSeen;

    private static Choices Choices => Settings.Shared.Choices;
    public bool IsActive => state is Phase.Listening or Phase.Thinking;
    private static bool IsEnter(List<Order> o) => o is [Order.DoMove { Move: Move.Enter }];

    // MARK: Start and stop

    public void Start(bool literal = false) {
        // Holding the keys after a tap takes over from it.
        if (state == Phase.Listening) { endsOnQuiet = false; return; }
        // Still finishing the last one. The microphone is on already, so nothing said in the meantime gets lost.
        if (state == Phase.Thinking) {
            if (next == null) next = new() { IsLiteral = literal }; else { next.IsOver = next.IsClosed = next.EndsOnQuiet = false; }
            if (!microphoneIsOn) { microphoneIsOn = true; _ = OpenMicrophone(); }
            Hush.Begin();
            return;
        }
        if (!SpeechEngine.IsDownloaded) { Fail("The speech model isn’t downloaded yet. Open Settings to get it."); return; }
        if (Microphone.Feed == null && !AudioDevices.IsAllowed) { Fail("iMutter needs the microphone.", () => Shell.Open("ms-settings:privacy-microphone")); return; }
        Note = null;
        Timers.Shared.Silence();
        isLiteral = literal || Choices.Literal;
        IsHandsFree = isObeying = endsOnQuiet = false;
        Listen();
    }
    private async Task<bool> OpenMicrophone() { try { await microphone.Start(Choices.Microphone); return true; } catch { return false; } }

    /// Shift joined the talk keys a moment late.
    public void BecomeLiteral() { if (next != null) next.IsLiteral = true; else if (state == Phase.Listening && (Field?.Typed ?? "") == "") { isLiteral = true; Heading = ""; } }

    /// What was said while the last words were still being finished.
    private void Begin(Next n) {
        isLiteral = n.IsLiteral || Choices.Literal; IsHandsFree = n.IsHandsFree; isObeying = false; endsOnQuiet = n.EndsOnQuiet;
        Listen(early: [.. n.Sound], isClosed: n.IsClosed);
        if (n.IsOver && state == Phase.Listening) Stop();
    }
    private void CloseMicrophone() { microphoneIsOn = false; microphone.Stop(); }

    /// `again` is for going on after an order, with the keys still held. `early` is sound from before it was this one's turn.
    private void Listen(bool again = false, float[]? early = null, bool isClosed = false) {
        int mine = ++round; var c = Choices;
        loopStop?.Cancel(); var stop = loopStop = new();
        steady = new(); obeyedFrom = ""; still = null; target = null; quiet = 0; printedFrom = ""; printing = null;
        Caption = ""; Heading = "";
        clipboard = c.Snippets.Any(s => s.Get.Contains("[clipboard]")) ? Clip.Read() : null;
        checkedEarlier = false; isCaught = Catcher != null && Main.IsFront; Field = null;
        var rules = c.Rules; var comp = composer = new(rules) { Matcher = c.Words.Count == 0 ? null : new(c.Words.Select(w => w.Word)) };
        comp.OnChange = () => Main.Post(() => { if (composer == comp) ShowLive(); });
        var ears = listener = new(chime: again || early != null ? null : Chime.Leak(), early: early, keepsVoice: c.OnlyMyVoice && Voice.IsReady ? Voice.IsMe : null);
        State = Phase.Listening;
        settling = isCaught ? Task.CompletedTask : Settle(mine, again, comp, rules);
        if (!again && early == null) Greet(mine, c);
        else Hush.Begin();
        if (isCaught && !isLiteral) _ = Task.Run(() => Cleaner.WarmUp(rules));
        loop = Loop(mine, c, comp, ears, again, isClosed, stop.Token);
    }

    /// The sound and the quiet wait a blink, in case the keys were for something else, like Ctrl+Win+Left.
    private async void Greet(int mine, Choices c) {
        await Task.Delay(c.TalkKey.Key == 0 ? 90 : 0);
        if (mine != round || state != Phase.Listening) return;
        if (c.PausesMusic) Music.Pause();
        Chime.Play(Chime.Kind.Start);
        // The start sound has to finish first.
        Hush.Begin(Chime.Length(Chime.Kind.Start));
    }

    private async Task Settle(int mine, bool again, Composer comp, CleanRules rules) {
        var made = await TypingField.Make();
        if (mine != round) return;
        if (made == null) { if (again) End(); else Fail("There’s nowhere to type."); return; }
        if (Choices.SkipsPasswords && made.IsPassword) { if (again) End(); else Fail("iMutter doesn’t type in password fields."); return; }
        FinishWatching();
        SettleIn(made);
        bool edits = made.Selection != "";
        if (!isLiteral) _ = Task.Run(async () => { if (edits) await Editor.WarmUp(); else await Cleaner.WarmUp(rules); });
        if (Choices.UsesNearbyText) LookAround(comp, made, mine);
    }

    private async Task Loop(int mine, Choices c, Composer comp, LiveListener ears, bool again, bool isClosed, CancellationToken stop) {
        bool Mine() => mine == round && state == Phase.Listening && !stop.IsCancellationRequested;
        // It can still be on from before.
        if (!isClosed && !microphoneIsOn) { microphoneIsOn = true; if (!await OpenMicrophone()) { if (mine == round) Fail("The microphone didn’t start."); return; } }
        if (settling != null) await settling;
        bool isNew = again;
        while (Mine()) {
            ears.Add(microphone.Take());
            Heard? heard = null;
            try { heard = await Task.Run(() => ears.Read(stop)); } catch (OperationCanceledException) { } catch (Trouble t) { if (mine == round) Fail(t.Message); return; } catch { }
            if (!Mine()) return;
            if (heard != null) {
                var words = Sorted(Rules.Heard(steady.Take(heard), c, Field?.Place ?? new(), isLiteral));
                // The app that just opened may have needed a moment to put the cursor somewhere.
                if (isNew && words != "" && !isCaught) { isNew = false; var made = await TypingField.Make(); if (!Mine()) return; if (made != null && !(c.SkipsPasswords && made.IsPassword)) { SettleIn(made); if (c.UsesNearbyText) LookAround(comp, made, mine); } }
                await ReachEarlier(words);
                if (!Mine()) return;
                if (!isLiteral && Heading == "") comp.Hear(words, heard.Quiet); else comp.HearOnly(words);
                quiet = heard.Quiet;
                ShowLive();
                if (endsOnQuiet && heard.Quiet >= 0.6 && heard.Text != "") { Stop(); return; }
                if (heard.Quiet >= 0.8) {
                    var wish = await WishSoFar(words, ears, mine);
                    if (!Mine()) return;
                    if (wish != null) { Obey(wish, words); return; }
                    PrintSoFar(mine);
                }
            }
            // Only a tap after all.
            if (endsOnQuiet && Mine() && ears.Seconds > 1.1 && ears.Text == "") { Cancel(true); return; }
            try { await Task.Delay(70, stop); } catch { return; }
        }
    }

    private void SettleIn(TypingField made) {
        Field = made;
        Heading = made.Selection.Length is > 0 and < 4000 && !isLiteral ? "Change the selected text" : "";
        around = new();
        Brands.Add(Apps.All.Select(a => a.Name));
        if (!Choices.DoesOrders || isLiteral) return;
        var sum = Actions.LastSum;
        around = new() {
            Apps = Apps.All, Before = made.Element == null ? null : made.Place.Before, IsBrowser = Ui.IsBrowser(made.Place.Bundle), HasSelection = made.Selection != "",
            HasDraft = previous != null && previous.Field.Window == made.Window && (DateTime.Now - previous.Date).TotalSeconds < 120, Commands = Choices.Commands, JustDid = Recent != null, IsChat = Rules.StyleFor(made.Place, Choices)?.Name == "Texting",
            Last = sum is { } s && (DateTime.Now - s.Date).TotalMinutes < 30 ? s.Sum : null, IsLastFresh = sum is { } f && (DateTime.Now - f.Date).TotalSeconds < 120,
            HasTimer = Timers.Shared.Items.Count > 0, HasRung = Timers.Shared.HasRung, HasMusic = Music.IsAround, IsTranscribing = Transcriber.Shared.IsWorking
        };
    }

    /// Reads what's on screen while the person talks, so it never makes them wait.
    private async void LookAround(Composer comp, TypingField field, int mine) {
        var screen = await ScreenReader.Read(field);
        if (mine != round) return;
        field.Place.Site = screen.Site; field.Place.Box = screen.Box;
        var known = Choices.Words.Select(w => w.Word).ToList(); var app = field.Place.AppName;
        var matcher = await Task.Run(() => new SoundMatcher([.. known, .. Screen.Terms(screen.Text), .. screen.Owners(app)]));
        if (mine == round) comp.Matcher = matcher;
    }

    private string Sorted(string words) => composer?.Matcher?.Fixed(words) ?? words;

    public void GoHandsFree() {
        if (next != null) { next.IsHandsFree = true; next.EndsOnQuiet = false; return; }
        if (state != Phase.Listening) Start(isLiteral);
        if (state == Phase.Listening) { IsHandsFree = true; endsOnQuiet = false; }
    }

    /// The keys were tapped once. Without a second tap, this goes on only if someone is talking, until they stop.
    public async void Tapped() {
        int mine = round; bool waits = next != null;
        await Task.Delay(420);
        if (next != null) { if (!next.IsHandsFree) next.EndsOnQuiet = true; } else if ((round == mine || waits) && state == Phase.Listening && !IsHandsFree) endsOnQuiet = true;
    }

    /// The talk key turned out to be part of another shortcut. Only what it started goes away, never the words from before.
    public void Abort() {
        if (next != null) { next = null; if (state == Phase.Thinking && !isObeying) { CloseMicrophone(); Hush.End(); } return; }
        if (state == Phase.Listening) Cancel(true);
    }

    public void Disturb() { if (IsActive) Field?.Disturb(); else previous?.Field.Disturb(); }

    /// "Change Tuesday to Thursday" right after a dictation is about that dictation.
    private async Task ReachEarlier(string words) {
        if (checkedEarlier || words == "") return;
        checkedEarlier = true;
        if (isLiteral || !Choices.VoiceEdits || !Composer.ChangesEarlier(words) || previous is not { } p || Field is not { } f || (DateTime.Now - p.Date).TotalSeconds >= 120 || !await f.Resume(p.Field)) return;
        if (composer != null) composer.Earlier = p.Text;
    }

    /// Escape: take back what was typed. The words can still be brought back for a moment, and stay in Recent.
    public void Cancel(bool quietly = false) {
        if (!IsActive) return;
        next = null;
        var words = composer is { } co ? Rules.Finish(co.Plain, Choices, Field?.Place ?? new(), clipboard, literal: isLiteral).Text : ""; bool isLost = !isCaught && !isObeying && Phrase.Bare(words) != "";
        round++; loopStop?.Cancel(); composer?.Cancel(); target = null;
        var field = Field; var before = composer?.Earlier ?? "";
        _ = TakeAway(writer, field, before);
        if (isCaught) Catcher?.Invoke("", true);
        if (isLost) History.Shared.Keep(words, field?.Place.AppName ?? "");
        Paths.Delete(Paths.Unfinished);
        End(quietly);
        if (isLost && !quietly && field != null) Say("Canceled.", button: "Bring it back", lasts: 8, action: () => PutBack(words, field));
    }
    private static async Task TakeAway(Task? writer, TypingField? field, string before) { if (writer != null) await writer; if (field != null && field.Typed != before) await field.Write(before); }

    /// Types words that were taken away, or copies them if their place is gone.
    private async void PutBack(string words, TypingField field) {
        if (writer != null) await writer;
        if (await field.ReturnIfPossible() && await field.Write(words)) previous = new(field, words, DateTime.Now); else { Clip.Write(words); Say("The words are copied."); }
    }

    public async void Stop() {
        if (state == Phase.Thinking && next is { } n) {
            n.IsOver = true;
            // The last syllable is still on its way from the hardware.
            await Task.Delay(120);
            if (state != Phase.Thinking || next != n || !n.IsOver || n.IsClosed) return;
            n.Sound.AddRange(microphone.Take()); n.IsClosed = true;
            if (!isObeying) CloseMicrophone();
            return;
        }
        if (isObeying) letGo = true;
        if (state != Phase.Listening || listener is not { } ears || composer is not { } comp) return;
        int mine = round; var c = Choices; bool literal = isLiteral;
        State = Phase.Thinking;
        loopStop?.Cancel();
        if (!literal) comp.Prepare();
        await Task.Delay(120);
        ears.Add(microphone.Take());
        // Unless someone is already talking again.
        if (next == null) { CloseMicrophone(); Hush.End(); Music.Resume(); }
        if (loop != null) await loop;
        if (settling != null) await settling;
        if (mine != round) return;
        Heard heard;
        try { heard = await Task.Run(ears.Finish); } catch (Exception e) { if (mine == round) Fail(e is Trouble t ? t.Message : "iMutter couldn’t read that."); return; }
        if (mine != round) return;
        var words = Sorted(Rules.Heard(heard.Text, c, Field?.Place ?? new(), literal));
        // Words that were already understood don't vanish because the last read missed them.
        if (words == "" && !Phrase.Matches(LiveListener.Hums, comp.Heard)) words = comp.Heard;
        if (words == "") {
            target = null;
            if (writer != null) await writer;
            if (Field != null) await Field.Write(comp.Earlier);
            bool spoke = ears.HadVoice;
            End();
            if (spoke && state == Phase.Idle && !isCaught) Say("iMutter heard you, but couldn’t make out any words.");
            return;
        }
        if (!literal && !isCaught && Field is { } here && await WishIn(words) is { } wish) {
            if (mine != round) return;
            await Follow(wish, words, here);
            if (mine == round) End();
            return;
        }
        if (mine != round) return;
        await ReachEarlier(words);
        bool sends = false;
        if (!literal && MayEnter) {
            if (Spoken.BeforeEnter(words, c.SendIt, c.PressesEnter) is string kept) { sends = true; words = kept; }
            else if (Spoken.MaybeEnter(words, c.SendIt, c.PressesEnter) is { } maybe && await Orders.EndsWithSending(words, comp.Rules)) { sends = true; words = maybe.Before; }
            if (mine != round) return;
        }
        double seconds = ears.Seconds;
        if (Field is { Selection.Length: > 0 and < 4000 } chosen && !literal) { await ReplaceSelection(chosen, words, seconds, mine); return; }
        Shape(comp, Field?.Place ?? new(), c);
        var text = literal ? comp.PlainOf(words) : await comp.Finish(words);
        if (mine != round) return;
        var made = Rules.Finish(text, c, Field?.Place ?? new(), clipboard, literal: literal);
        text = await Task.Run(() => Plugin.Apply(made.Text, c.PluginsOn));
        await Deliver(text, words, made, seconds, sends, mine);
    }

    private bool MayEnter => Choices.SendItEverywhere || Choices.SendItApps.Contains(Field?.Place.Bundle ?? "");

    // MARK: Orders

    private abstract record Wish { public sealed record Do(List<Order> Orders) : Wish; public sealed record Sorry(Regret Regret) : Wish; }

    /// What to do, if what was said is something to do. Nil for words to type.
    private async Task<Wish?> WishIn(string words) {
        var c = Choices;
        if (Recent != null && Orders.Regrets(words) is { } regret) return new Wish.Sorry(regret);
        var found = c.DoesOrders || c.SendIt || c.PressesEnter ? Orders.Read(words, around) : null;
        bool isReal = TypingField.Pretend == null, isEmpty = around.Before?.Trim() == ""; Wish Click(string name) => new Wish.Do([new Order.Click(name)]);
        // "Click the link" can be part of a message, so there has to be one to click.
        if (c.DoesOrders && found is [Order.Click click] && around.Before != null && isReal && (await Clicker.Find(click.Name))?.IsUnsure != false) {
            // In an empty box, the model may still know which one it is.
            if (around.IsChat || !isEmpty || await Clicker.Guess(click.Name) == null) return null;
        }
        if (found == null && c.DoesOrders && isReal) {
            // "Start the timer", if there's a button on the screen that does it.
            if (Orders.ReadPress(words, around, Field is { Place.Box: not Box.Text }) is { } press && await Clicker.Find(press) != null) return new Wish.Do([new Order.DoPress(press)]);
            // "Press liked videos", if that's on the screen. While something's being written, it has to be a clear match.
            if (Orders.Named(words, around) is var (name, isPress)) {
                bool isWriting = around.IsChat || (around.Before?.Trim() is { Length: > 0 } && Field?.Place.Box == Box.Text);
                if ((isPress || !isWriting) && await Clicker.Find(name) is { IsUnsure: false } hit && hit.Score >= (isWriting ? 80 : isPress ? 58 : around.Before == null ? 66 : 80)) return Click(name);
                // With nowhere to type, it can't be anything else. And in an empty box, only if the model finds it.
                if (isPress && !isWriting) { if (around.Before == null && Field?.Element == null) return Click(name); if (await Clicker.Guess(name) != null) return Click(name); }
            }
            // "Like this video". Only what's harmless, because nobody said to press anything.
            if (Field?.Element == null && !Orders.IsUnclear(words, around) && Orders.Wanted(words, around) is var (wanted, isAction) && !Clicking.IsSerious(wanted)) {
                if (await Clicker.Find(wanted) is { IsUnsure: false, Score: >= 80 }) return Click(wanted);
                if (isAction && await Clicker.Guess(wanted, true) != null) return Click(wanted);
            }
        }
        if (found == null && c.DoesOrders && composer != null && Orders.IsUnclear(words, around)) found = await Orders.Ask(words, around, composer.Rules);
        if (found == null) return null;
        if (IsEnter(found)) { bool isSend = !Phrase.Matches(@"\b(enter|return)\b", words); return MayEnter && (isSend ? c.SendIt : c.PressesEnter) ? new Wish.Do(found) : null; }
        return c.DoesOrders ? new Wish.Do(found) : null;
    }

    /// The same, for when the speaker stops but still holds the keys.
    private async Task<Wish?> WishSoFar(string words, LiveListener ears, int mine) {
        if (isLiteral || isCaught || Field == null || words == "" || words == obeyedFrom) return null;
        obeyedFrom = words;
        if (await WishIn(words) is not { } found) return null;
        if (found is Wish.Do { Orders: var orders }) {
            // A sent message can't be taken back, so that waits until the keys are let go.
            if (IsEnter(orders) || (Orders.Read(words, around) == null && Orders.IsCutOff(words))) return null;
            // "Remind me to call Mom" may go on with "at 5".
            if (still?.Words != words) still = (words, DateTime.Now);
            if (0.8 + (DateTime.Now - still!.Value.Date).TotalSeconds < Orders.Patience(orders)) { obeyedFrom = ""; return null; }
        }
        // Still quiet, after thinking about it?
        ears.Add(microphone.Take());
        Heard? now; try { now = await Task.Run(() => ears.Read()); } catch { obeyedFrom = ""; return null; }
        // Nothing at all to read is as quiet as it gets.
        if ((now?.Quiet ?? 1) < 0.8 || mine != round || state != Phase.Listening) { obeyedFrom = ""; return null; }
        return found;
    }

    /// Does it right away, then keeps listening until the keys are let go.
    private async void Obey(Wish wish, string words) {
        if (Field is not { } field) return;
        int mine = ++round;
        isObeying = true; letGo = false;
        composer?.Cancel();
        State = Phase.Thinking;
        await Follow(wish, words, field);
        if (mine != round) return;
        isObeying = false;
        if (letGo || next != null) End(); else Listen(again: true);
    }

    private async Task Follow(Wish wish, string words, TypingField field) {
        target = null;
        if (writer != null) await writer;
        // Words that were typed along the way weren't meant to be there. If they were after all, they're in Recent.
        if (wish is Wish.Do { Orders: var o } && !IsEnter(o) && Phrase.Words(words).Count >= 6) History.Shared.Keep(words, field.Place.AppName);
        if (field.Typed != "") await field.Write("");
        Paths.Delete(Paths.Unfinished);
        if (wish is Wish.Sorry sorry) { await TakeBack(sorry.Regret == Regret.Type); return; }
        var orders = ((Wish.Do)wish).Orders;
        if (!field.IsAppInFront) return;
        // Changing the sound, or hearing it, needs it to be on.
        if (orders.Any(x => x is Order.DoMedia or Order.Volume or Order.Custom)) Hush.End();
        var (result, back) = await Actions.Run(orders, field);
        previous = null;
        did = new(words, field, back);
        switch (result) {
            case Result.Answer a: Say(a.What, a.Title, "Type it instead", 12, action: TypeInstead); break;
            case Result.Done d: if (!IsEnter(orders)) Say(d.What, button: "Type it instead", action: TypeInstead); break;
            case Result.Failed f: Say(f.Why, button: "Type it instead", action: TypeInstead); break;
        }
    }

    /// The button, which can be clicked while the keys are still held.
    private async void TypeInstead() {
        bool wasListening = state == Phase.Listening;
        if (isObeying || state == Phase.Thinking) return;
        if (wasListening) { round++; loopStop?.Cancel(); composer?.Cancel(); isObeying = true; letGo = false; State = Phase.Thinking; }
        int mine = round;
        await TakeBack(true);
        if (!wasListening || mine != round) return;
        isObeying = false;
        if (letGo || next != null) End(); else Listen(again: true);
    }

    /// Puts things back how they were, and types the words if that's what they were for.
    private async Task TakeBack(bool types) {
        if (did is not { } last) return;
        did = null; Note = null;
        bool worked = await last.Back();
        if (TypingField.Pretend == null) await Ui.Bring(last.Field.Window);
        if (!types) { Say(worked ? "Took it back." : "That can’t be undone."); return; }
        // Back to where the words belonged, if that's still there.
        for (int i = 0; i < 20 && !await last.Field.IsInFront(); i++) await Task.Delay(50);
        var text = Rules.Finish(last.Words, Choices, last.Field.Place).Text;
        if (await last.Field.IsInFront() && (last.Field.Element != null || TypingField.Pretend != null)) {
            // The click on the button wasn't leaving.
            var fresh = await TypingField.Make();
            if (fresh != null && await fresh.Write(text)) { previous = new(fresh, text, DateTime.Now); if (!worked) Say("Typed it, but the rest can’t be undone."); return; }
        }
        Clip.Write(text); Say("The words are copied.");
    }

    private async Task Deliver(string made, string raw, Rules.Result result, double seconds, bool sends, int mine) {
        target = null;
        if (writer != null) await writer;
        if (mine != round) return;
        // The words as they were said, in case the cleaned ones aren't what was meant.
        var kept = Rules.Finish(composer?.PlainOf(raw) ?? raw, Choices, Field?.Place ?? new()).Text; var text = made;
        // Nothing left, and nobody asked for that: the cleaning went wrong.
        if (Phrase.Bare(text) == "" && Phrase.Bare(raw) != "" && Phrase.Bare(Quotes.Write(raw)) != "" && !Cleaner.AsksToErase(raw)) { text = kept; result = new() { Text = kept }; }
        string app = Field?.Place.AppName ?? "iMutter", earlier = composer?.Earlier ?? "", said = earlier == "" || !text.StartsWith(earlier, StringComparison.Ordinal) ? text : text[earlier.Length..];
        var item = new Dictated { App = app, Raw = raw, Text = said.Trim(' ', '\t'), Seconds = seconds };
        bool changed = Cleaner.ReachesBack(raw) && Phrase.Words(said).Count < Phrase.Words(raw).Count;
        void Save() { History.Shared.Add(item, changed ? 1 : 0); Paths.Delete(Paths.Unfinished); }
        if (isCaught) { Save(); Catcher?.Invoke(text, true); End(); return; }
        if (Field is not { } field) { Save(); End(); return; }
        did = null; var old = field.Typed;
        if (!await field.ReturnIfPossible() || !await field.Write(text)) {
            Save(); Clip.Write(said.Trim(' ', '\t')); End();
            Say("You moved, so iMutter stopped typing. The full text is copied.");
            return;
        }
        Save();
        Shimmer(old, text, field);
        if (result.WantedBold && field.Place.Format != Format.Markdown && !(result.Bold.Count > 0 && await field.Bold(result.Bold))) Say("This app can’t do bold here.");
        if (result.Blank is string blank) await field.Select(blank);
        previous = new(field, text, DateTime.Now);
        WatchForFixes();
        if (sends) { await Task.Delay(80); if (await field.IsInFront()) field.PressEnter(); previous = null; }
        bool isGone = Phrase.Bare(text) == "", shrank = Phrase.Words(kept).Count >= 8 && Phrase.Words(text).Count * 5 < Phrase.Words(kept).Count * 2, wasEdited = composer?.AppliedEdit == true, hasNext = next != null;
        End();
        if (isGone && !sends && !hasNext) {
            // "Scratch that" after an earlier dictation brings back that one, without the words that erased it.
            var back = earlier == "" ? kept : earlier;
            History.Shared.Keep(back, app);
            Say("Took it back.", button: "Undo", lasts: 10, action: () => PutBack(back, field));
        } else if ((wasEdited || shrank) && Note == null && kept != text && !sends && !hasNext)
            Say("Edited what you said.", button: "Keep my words", lasts: shrank ? 10 : null, action: async () => { if (await field.ReturnIfPossible() && await field.Write(kept)) previous = new(field, kept, DateTime.Now); else { Clip.Write(kept); Say("Copied your words instead."); } });
    }

    private async Task ReplaceSelection(TypingField field, string words, double seconds, int mine) {
        var chosen = field.Selection; string? o;
        if (Phrase.Words(chosen).Count <= 3 && Phrase.Words(words).Count <= 3 && !Phrase.Matches(@"\b(make|delete|remove|bold|caps|uppercase|lowercase|capital|fix|shorter|longer|emoji|translate|turn|list)\b", words)) o = words;
        else try { o = await Task.Run(() => Editor.Edit(chosen, words)); } catch { o = null; }
        if (mine != round) return;
        // Only words that ask for it can make the selected text disappear.
        if (o != null && o.Trim() == "" && !Phrase.Matches(@"\b(delete|remove|erase|clear|cut|get rid|take (it|this|that|them) (out|away)|scratch|strike|undo)\b", words)) o = null;
        if (o != null) {
            // A replacement inside a sentence matches the capitals and ending of what it replaces.
            if (o.EndsWith('.') && !chosen.EndsWith('.') && Phrase.Words(o).Count <= 6) o = o[..^1];
            if (chosen.FirstChar() is char a && char.IsLower(a) && o.FirstChar() is char b && char.IsUpper(b) && !Rules.IsProper(o.PrefixWhile(char.IsLetter)) && Phrase.Words(o).Count <= 6) o = o.LowFirst();
            var place = field.Place with { Before = null, After = null }; var plain = Settings.Read(System.Text.Json.JsonSerializer.Serialize(Choices, Settings.Json)); plain.StyleForApp = []; plain.OtherStyle = "";
            o = Rules.Finish(o, plain, place, clipboard).Text;
        }
        if (o == null || !await field.ReturnIfPossible() || !await field.ReplaceSelection(o)) { if (o != null) Clip.Write(o); Fail(o == null ? "Couldn’t change the selected text. It’s still how it was." : "Couldn’t change the selected text. The new version is copied."); return; }
        History.Shared.Add(new() { App = field.Place.AppName, Raw = words, Text = o, Seconds = seconds }, 0);
        previous = new(field, o, DateTime.Now);
        End();
        Say(o == "" ? "Deleted the selected text." : o, o == "" ? "" : "Changed to", "Undo", action: async () => { if (await field.ReturnIfPossible()) await field.Write(chosen); });
    }

    private void End(bool quietly = false) {
        isObeying = false; endsOnQuiet = false; IsHandsFree = false; State = Phase.Idle; Caption = ""; Heading = "";
        // Someone is already talking again, so the microphone stays on and there's no sound for it to hear.
        if (next is { } n) { next = null; Begin(n); return; }
        CloseMicrophone(); Hush.End(); Music.Resume();
        if (!quietly) Chime.Play(Chime.Kind.Stop);
        Keys.Reset();
    }

    // MARK: Live typing

    private void ShowLive() {
        if (state != Phase.Listening || composer is not { } comp) return;
        Paths.Write(Paths.Unfinished, comp.Plain);
        var text = Rules.Finish(isLiteral ? comp.Plain : comp.Text, Choices, Field?.Place ?? new(), clipboard, false, isLiteral).Text;
        if (isCaught) { Catcher?.Invoke(text, false); return; }
        if (Field is not { } field) return;
        if (field.Selection != "") { Caption = comp.Plain; return; }
        if (Choices.ThinkOutLoud && !isLiteral) { Caption = Rules.Finish(comp.Settled, Choices, field.Place, clipboard, false).Text.Trim(' ', '\t'); return; }
        Type(text);
    }

    private void Shape(Composer comp, Place place, Choices c) { comp.MakesParagraphs = !isCaught && Rules.WantsParagraphs(place, c); comp.IsFormal = !isCaught && Rules.StyleFor(place, c)?.Feel == Tone.Formal; }

    /// The speaker stopped for a moment, so what's finished gets typed. Then nothing moves until the next stop.
    private void PrintSoFar(int mine) {
        var c = Choices;
        if (printing is { IsCompleted: false } || !c.ThinkOutLoud || isLiteral || isCaught || Field is not { Selection: "" } field || composer is not { } comp || comp.Plain == printedFrom) return;
        printedFrom = comp.Plain;
        Shape(comp, field.Place, c);
        printing = Print();
        async Task Print() {
            // An order isn't typed, and nor is a "send it" that may be one.
            var words = comp.Plain;
            if (Recent != null && (Orders.SoundsSorry(words) || Orders.Regrets(words) != null)) return;
            if (Orders.Read(words, around) is { } found && (c.DoesOrders || IsEnter(found))) return;
            if (c.DoesOrders && (Orders.IsUnclear(words, around) || Orders.IsBeginning(words))) return;
            var text = await comp.Printable(s => Spoken.BeforeEnter(s, c.SendIt, c.PressesEnter) ?? Spoken.MaybeEnter(s, c.SendIt, c.PressesEnter)?.Before ?? s);
            // Talking again, or done: this isn't the moment any more.
            if (text == null || mine != round || state != Phase.Listening || quiet < 0.8) return;
            var o = Rules.Finish(text, c, field.Place, clipboard).Text;
            if (o == "" || o == field.Typed) return;
            comp.DidPrint(text);
            Type(o);
        }
    }

    private void Type(string text) {
        target = text;
        if (writer is { IsCompleted: false } || Field is not { } field) return;
        writer = Work();
        async Task Work() {
            await Task.Yield();
            while (target is string now) { target = null; var old = field.Typed; if (!await field.Write(now)) break; Shimmer(old, now, field); }
        }
    }

    /// Glints over words that were changed after being typed.
    private async void Shimmer(string old, string now, TypingField field) {
        if (!Choices.Shimmer || old == "" || now.StartsWith(old, StringComparison.Ordinal)) return;
        int head = 0; while (head < old.Length && head < now.Length && old[head] == now[head]) head++;
        int tail = 0; while (tail < old.Length - head && tail < now.Length - head && old[^(tail + 1)] == now[^(tail + 1)]) tail++;
        int size = now.Length - head - tail;
        if (size is <= 1 or >= 160) return;
        if (await field.Bounds(head, size) is { Count: > 0 } spots) OnShimmer(spots);
    }

    // MARK: Messages

    /// `stays` until the button is pressed or someone talks.
    public async void Say(string text, string title = "", string? button = null, double? lasts = null, bool stays = false, Action? action = null) {
        var made = new Notice(text, title, button);
        Note = made; noticeAction = action;
        hiding?.Cancel(); var mine = hiding = new();
        if (stays) return;
        try {
            await Task.Delay((int)((lasts ?? (button == null ? 3.5 : 6)) * 1000), mine.Token);
            // Not while someone's about to click it.
            while (Overlay.IsOver) await Task.Delay(400, mine.Token);
        } catch { return; }
        if (Note?.Id == made.Id) { Note = null; if (state == Phase.Error) State = Phase.Idle; }
    }

    public void Fail(string text, Action? action = null) {
        round++; isObeying = false; loopStop?.Cancel();
        // The next words are already being said, and they shouldn't go down with these.
        if (next != null) { End(true); if (state == Phase.Listening) Say(text); return; }
        CloseMicrophone(); Hush.End(); Music.Resume(); Keys.Reset();
        IsHandsFree = false; Caption = ""; Heading = "";
        State = Phase.Error;
        Chime.Play(Chime.Kind.Error);
        Say(text, button: action == null ? null : "Fix", action: action);
    }

    /// Puts a message away without doing what its button does.
    public void HushNote() { hiding?.Cancel(); noticeAction = null; Note = null; if (state == Phase.Error) State = Phase.Idle; }
    public void PressNote() { var a = noticeAction; hiding?.Cancel(); Note = null; if (state == Phase.Error) State = Phase.Idle; a?.Invoke(); }

    // MARK: Learning

    /// Keeps an eye on what was just typed for a minute. A sent message is gone from its box, so the last version seen is what counts.
    private async void WatchForFixes() {
        watching?.Cancel(); lastSeen = null;
        if (!Choices.LearnsFromFixes && !Choices.LearnsStyle || previous?.Field is not { } field) return;
        var mine = watching = new();
        try {
            for (int i = 0; i < 60; i++) {
                await Task.Delay(1000, mine.Token);
                if (await field.CurrentText() is not { Length: > 0 } now) break;
                if (!mine.IsCancellationRequested) lastSeen = now;
            }
        } catch { return; }
        if (!mine.IsCancellationRequested) FinishWatching();
    }

    private void FinishWatching() {
        watching?.Cancel(); watching = null;
        var now = lastSeen; lastSeen = null;
        if (now == null || previous is not { } p || now == p.Text) return;
        Learn(p.Text, now, p.Field.Place);
    }

    /// Remembers a name the person fixed by hand, or the way they like things written.
    public void Learn(string old, string now, Place place) {
        if (Choices.LearnsStyle && Rules.StyleFor(place, Choices) is { } style && Choices.Styles.FindIndex(s => s.Name == style.Name) is >= 0 and var i) {
            var before = System.Text.Json.JsonSerializer.Serialize(style, Settings.Json);
            var learned = style.Learn(old.Trim(), now.Trim());
            if (learned.Count > 0) {
                Settings.Shared.Change(_ => { });
                if (previous != null) previous = previous with { Text = now };
                Say($"Learned: {learned.Joined(", ")}.", button: "Undo", action: () => Settings.Shared.Change(c => { int k = c.Styles.FindIndex(s => s.Name == style.Name); if (k >= 0) c.Styles[k] = System.Text.Json.JsonSerializer.Deserialize<WritingStyle>(before, Settings.Json)!; }));
                return;
            }
        }
        if (!Choices.LearnsFromFixes) return;
        foreach (var (heard, word) in Learning.Fixes(old, now)) {
            var known = Choices.Words.FirstOrDefault(w => w.Word == word);
            if (known?.HeardAs.Contains(heard) == true) continue;
            Settings.Shared.Change(c => { if (known != null) known.HeardAs.Add(heard); else c.Words.Add(new() { Word = word, HeardAs = [heard], Learned = true }); });
            Say($"Learned “{word}”.", button: "Undo", action: () => Settings.Shared.Change(c => { if (known != null) known.HeardAs.Remove(heard); else c.Words.RemoveAll(w => w.Word == word && w.Learned); }));
        }
    }
}
