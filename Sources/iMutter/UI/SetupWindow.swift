import SwiftUI

/// The first-launch guide. Also shown with only the permission page when one goes missing.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    static let shared = SetupWindow()
    enum Step: Int, CaseIterable { case hello, update, permissions, models, timing, cleanup, edits, style, shorthand, sounds, music, bubble, sending, orders, privacy, login, practice, click, find, done, news, catching }
    /// What to show people who update, by the version it came in. New people get the whole setup instead.
    static let news: [(version: String, steps: [Step])] = [("1.5", [.orders, .click, .catching, .login]), ("1.6", [.music])]
    private var window: NSWindow?
    /// The page that's showing.
    fileprivate(set) var step = Step.hello

    var isOpen: Bool { window?.isVisible == true }
    /// For the page that teaches clicking the black shape.
    @Observable final class Lesson { var isDone = false }
    let lesson = Lesson()
    func clickedShape() { if step == .click { lesson.isDone = true } else { comeBack() } }

    /// The page that teaches where Settings is.
    var isTeachingSettings: Bool { step == .find && window?.isVisible == true }

    func close() { window?.close() }

    /// A short tour of what's new, once, for someone who just updated. False if there's nothing they haven't seen.
    func showNews() -> Bool {
        let c = Settings.shared.choices
        let new = Self.news.filter { c.seenVersion.compare($0.version, options: .numeric) == .orderedAscending }.flatMap(\.steps)
        guard c.didSetup, !new.isEmpty else { return false }
        // An update can make macOS forget what was allowed, and nothing works without that.
        let isMissing = !AX.isAllowed || !MicrophoneAccess.isAllowed
        show(step: .news, tour: [.news] + (isMissing ? [.permissions] : []) + new.filter { ($0 != .click || c.showsBubble) && ($0 != .login || !LoginItem.isOn) })
        return true
    }
    private var isTour = false
    /// Only for trying it out: what happens after the tour.
    var onTourEnd: (() -> Void)?

    func show(onlyMissing: Bool = false, step: Step = .hello, tour: [Step]? = nil) {
        if let window, window.isVisible { Windows.shared.show(window); return }
        isTour = tour != nil
        if !onlyMissing, !isTour { Updates.shared.check(quietly: true) }
        let view = SetupView(onlyMissing: onlyMissing, step: onlyMissing ? .permissions : step, tour: tour) { [weak self] in self?.close() }
        let made = appWindow(isTour ? "What’s new in iMutter" : "Set up iMutter", size: .init(width: 960, height: 640), resizes: false, view)
        made.delegate = self
        window = made
        Windows.shared.show(made)
    }

    /// Back in front after a macOS permission popup or System Settings.
    func comeBack() { if let window, window.isVisible { Windows.shared.front(window) } }

    func windowWillClose(_ notification: Notification) { if isTour { Settings.shared.choices.seenVersion = Updates.version; if let onTourEnd { Task { onTourEnd() } } }; Overlay.shared.isPreviewing = false; DragCard.shared.hide(); Dictation.shared.catcher = nil }
}

private struct SetupView: View {
    typealias Step = SetupWindow.Step
    let onlyMissing: Bool
    @State var step: Step
    /// Only these pages, for someone who updated.
    var tour: [Step]?
    let close: () -> Void
    @State private var settings = Settings.shared
    @State private var updates = Updates.shared
    @State private var goesBack = false
    @State private var opensAtLogin = LoginItem.isOn
    @State private var style = "Texting"
    @State private var playedAt: Date?
    @State private var practice = PracticeModel()

    var body: some View {
        ZStack {
            if step == .news { News(start: { go(1) }, skip: close).transition(.opacity) } else if step == .hello { Hello { Task { await updates.settle(); if step == .hello { go(1) } } }.transition(.opacity) } else if step == .done { AllSet { settings.choices.didSetup = true; settings.choices.seenVersion = Updates.version; close(); SettingsWindow.shared.show(.general) }.transition(.opacity) } else {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollView {
                            page.padding(.horizontal, 40).padding(.top, 64).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
                        }.scrollBounceBehavior(.basedOnSize).id(step)
                            .transition(.asymmetric(insertion: .offset(x: goesBack ? -26 : 26).combined(with: .opacity), removal: .opacity))
                        footer
                    }.frame(width: 470)
                    ZStack { Sky(); stage.id(step).transition(.opacity.combined(with: .scale(scale: 0.96))) }
                        .clipShape(.rect(cornerRadius: 20)).padding([.vertical, .trailing], 12)
                }
            }
        }
        .onChange(of: step, initial: true) { SetupWindow.shared.step = step; Overlay.shared.isPreviewing = step == .bubble || step == .click }
        .onChange(of: step) { if step == .practice { practice.begin() } else { practice.end() } }
        .onAppear { if step == .practice { practice.begin() } }
        .onDisappear { practice.end() }
    }

    private var steps: [Step] { if let tour { return tour }; return Step.allCases.filter { $0 != .news && $0 != .catching }.filter { $0 == step || ($0 != .models || !Downloads.shared.isReady) && ($0 != .update || updates.found != nil) && ($0 != .click || settings.choices.showsBubble) } }
    private func setLogin(_ on: Bool) { LoginItem.set(on); opensAtLogin = LoginItem.isOn }
    private func go(_ by: Int) {
        guard let at = steps.firstIndex(of: step), steps.indices.contains(at + by) else { return }
        goesBack = by < 0
        let next = steps[at + by]
        withAnimation(.smooth(duration: 0.5)) { step = next }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !onlyMissing {
                GeometryReader { g in
                    Capsule().fill(line).overlay(alignment: .leading) { Capsule().fill(ink).frame(width: g.size.width * Double(steps.firstIndex(of: step) ?? 0) / Double(steps.count - 1)) }
                }.frame(height: 4).accessibilityElement().accessibilityLabel("Step \(steps.firstIndex(of: step) ?? 0) of \(steps.count - 1)")
            }
            HStack(spacing: 10) {
                if onlyMissing { Spacer(); Button("Done", action: close).buttonStyle(MainButton()).keyboardShortcut(.defaultAction) } else {
                    Button("Back") { go(-1) }.buttonStyle(QuietButton()).disabled(step == .update && updates.isBusy)
                    Spacer()
                    if tour == nil, step.rawValue >= Step.timing.rawValue, step.rawValue < Step.practice.rawValue { Button("Keep the rest as is") { goesBack = false; withAnimation(.smooth(duration: 0.5)) { step = .practice } }.buttonStyle(.plain).foregroundStyle(faint).padding(.trailing, 8) }
                    if step == .update {
                        Button("Skip") { go(1) }.buttonStyle(.plain).foregroundStyle(faint).padding(.trailing, 8).disabled(updates.isBusy)
                        Button(updates.isBusy ? "Updating…" : updates.failed ? "Try again" : "Update") { updates.install() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(updates.isBusy)
                    } else { Button(step == .find ? "Finish" : step == tour?.last ? "Done" : "Continue") { if step == tour?.last { close() } else { go(1) } }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
                }
            }
        }.padding(.horizontal, 40).padding(.bottom, 30).padding(.top, 12)
    }

    private func heading(_ title: String, _ about: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(brand(33)).tracking(-0.8).fixedSize(horizontal: false, vertical: true)
            Text(about).font(.system(size: 15)).foregroundStyle(faint).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }.padding(.bottom, 24).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var page: some View {
        @Bindable var settings = settings
        let c = $settings.choices
        VStack(alignment: .leading, spacing: 0) {
            switch step {
            case .update:
                heading("There’s a newer iMutter", "Get it now, before you set everything up. iMutter closes for a second, then opens again.")
                Card {
                    Row(title: "You have") { Text(Updates.version).foregroundStyle(faint) }
                    Row(title: "Newest") { Text(updates.found?.version ?? Updates.version).fontWeight(.semibold) }
                }
                if updates.isBusy { HStack(spacing: 9) { ProgressView().controlSize(.small); Text(updates.message) }.font(.system(size: 14)).foregroundStyle(faint).padding(.top, 18) } else if updates.failed {
                    HStack(spacing: 14) { Label(updates.message, systemImage: "exclamationmark.triangle").font(.system(size: 14)); Button("Open GitHub") { updates.openPage() } }.padding(.top, 18)
                }
            case .permissions: PermissionsStep(onlyMissing: onlyMissing, heading: heading)
            case .models:
                heading("Give it a brain", "iMutter thinks on your Mac, so it needs one big download. You can keep going while it runs.")
                ModelsStep()
            case .timing:
                heading("When should words show up?", "Both ways fix what you say. This only changes when you see it.")
                VStack(spacing: 10) {
                    Option(title: "Once it’s sure", about: "Clean text lands whenever you pause.", isOn: c.wrappedValue.thinkOutLoud, icon: "text.badge.checkmark") { settings.choices.thinkOutLoud = true }
                    Option(title: "While I talk", about: "Words land as you say them, then get fixed.", isOn: !c.wrappedValue.thinkOutLoud, icon: "text.cursor") { settings.choices.thinkOutLoud = false }
                }
            case .cleanup:
                heading("What about your ums?", "Words like um, uh, like and you know.")
                VStack(spacing: 10) {
                    Option(title: "Remove them", about: "Cleaner sentences.", isOn: c.wrappedValue.fillers == .remove) { settings.choices.fillers = .remove }
                    Option(title: "Keep a few", about: "Drops um and uh, keeps the ones that sound like you.", isOn: c.wrappedValue.fillers == .few) { settings.choices.fillers = .few }
                    Option(title: "Keep them all", about: "Every last um.", isOn: c.wrappedValue.fillers == .all) { settings.choices.fillers = .all }
                }
                Card { Switch("Make paragraphs", "Breaks up long dictations where the subject changes.", on: c.makesParagraphs) }.padding(.top, 14)
            case .edits:
                heading("Change it by talking", "Say “scratch that” or “change red to blue” and it happens. You can also select text and say what to do with it.")
                Card {
                    Switch("Edit with my voice", on: c.voiceEdits)
                    Switch("Learn names I fix", "Correct a name once and iMutter remembers it.", on: c.learnsFromFixes)
                }
            case .style:
                heading("How do you type?", "Retype the sentence the way you’d really send it. iMutter copies your capitals and punctuation in each kind of app.")
                StyleQuiz(c: c, shown: $style)
            case .shorthand:
                heading("Any shortcuts?", "Tap the ones you use when texting. If you fix one later, iMutter learns it.")
                if let i = settings.choices.styles.firstIndex(where: { $0.name == "Texting" }) { ShorthandPicker(style: c.styles[i]) }
            case .sounds:
                heading("Pick your sound", "Plays when iMutter starts and stops listening. Click one to hear it.")
                SoundPicker(c: c, playedAt: $playedAt)
            case .music:
                heading("Quiet while you talk?", "If a song or video is playing out loud, iMutter can hear it too.")
                MusicCard(c: c)
            case .bubble:
                heading("See it listening", "That’s the real one, on the side of your screen. It slides out while you talk, with your words in it, then gets out of the way.")
                Card {
                    Switch("Show it while I talk", on: c.showsBubble)
                    SizeRow(c: c)
                    Pick("Where", "Which side of the screen it comes out of.", c.side)
                }
            case .sending:
                heading("Say “send it”", "End with that, “enter” or “press enter”, and the message goes out hands-free. “Did you send it?” still gets typed.")
                SendItCard(c: c, title: "")
            case .orders:
                heading("Want an assistant too?", "It can open things, search, do math, set timers and reminders, and pick the next song. Just say it. If you didn’t mean it, say “no no, type it”.")
                VStack(spacing: 10) {
                    Option(title: "Yes, help me out", about: "Does things when that’s all you say. In the middle of a sentence, they’re just words.", isOn: c.wrappedValue.doesOrders) { settings.choices.doesOrders = true }
                    Option(title: "No, just type", about: "iMutter only types what you say. You can turn this on later in Settings.", isOn: !c.wrappedValue.doesOrders) { settings.choices.doesOrders = false }
                }
                if tour != nil { Text("You can make your own commands too! They’re in Settings, under Assistant.").font(.system(size: 13.5)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true).padding(.top, 16) }
            case .privacy:
                heading("It stays with you", "What you say stays on this Mac, unless you ask it to search for something. Choose what iMutter keeps here.")
                Card {
                    Pick("Remember what I said", "So you can copy it again from the menu bar.", c.history)
                    Pick("Free up memory", "Gives back about 3 GB when you’re not talking. The next use takes a moment longer.", c.unloadMinutes, unloadTimes)
                    MicrophonePick(c: c)
                }
            case .login:
                heading("Open when your Mac starts?", "Then it’s always ready when you want to talk. It just waits in your menu bar.")
                VStack(spacing: 10) {
                    Option(title: "Yes, open it for me", about: "You never have to think about it.", isOn: opensAtLogin) { setLogin(true) }
                    Option(title: "No, I’ll open it myself", about: "You can change this later in Settings.", isOn: !opensAtLogin) { setLogin(false) }
                }
            case .practice: PracticeStep(model: practice, heading: heading)
            case .click:
                heading("It’s a button too", "When the black shape is out, put your mouse on it. Click it, and iMutter opens. You can also drag a recording, a video or a link over there, and it writes down what’s said.")
                VStack(spacing: 10) { ClickLesson() }
            case .catching:
                heading("It’ll listen to videos for you", "Drag a recording, a video or a link to where the black shape comes out. You get everything they say as text.")
                Card {
                    Row(title: "Watching something?", about: "Push your mouse against that side of your screen, and click “Transcribe this video”.") { EmptyView() }
                    Row(title: "Got a link?", about: "You can paste it too. It’s in iMutter’s menu, under “Transcribe a file or link…”.") { EmptyView() }
                }
            case .find:
                heading("Where did it go?", "iMutter hides in your menu bar, at the top of your screen. Click the little black shape, then Settings, to change anything.")
                FindStep()
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private var stage: some View {
        @Bindable var settings = settings
        let c = settings.choices
        switch step {
        case .update: QuoteShow(examples: Scenes.hello, type: 48)
        case .permissions: PermissionStage()
        case .models: QuoteShow(examples: Scenes.models, type: 48)
        case .timing: scene(Scenes.live, follows: !c.thinkOutLoud).id(c.thinkOutLoud)
        case .cleanup: scene(Scenes.fillers(c.fillers)).id(c.fillers)
        case .edits: scene(Scenes.editing(c.voiceEdits)).id(c.voiceEdits)
        case .style: if let s = c.styles.first(where: { $0.name == style }) { StyleStage(style: s) }
        case .shorthand: if let s = c.styles.first(where: { $0.name == "Texting" }) { StyleStage(style: s, asks: "you still coming??", sample: "I don’t know, to be honest. I’m on my way though, because what the f*** is this traffic right now") }
        case .sounds: SoundStage(c: $settings.choices, playedAt: $playedAt)
        case .music: MusicStage(isOn: c.pausesMusic || c.mutesMac)
        case .bubble: DesktopStage(side: $settings.choices.side, size: c.bubbleSize).opacity(c.showsBubble ? 1 : 0.55).frame(height: 300).padding(28)
        case .sending: SendStage(isOn: c.pressesEnter || c.sendIt, order: c.sendIt || !c.pressesEnter ? "send it" : "press enter")
        case .orders: AssistantStage(isOn: c.doesOrders)
        case .privacy: QuoteShow(examples: Scenes.privacy, type: 48)
        case .login: LoginStage(isOn: opensAtLogin).id(opensAtLogin)
        case .practice: PracticeStage(model: practice)
        case .click: ClickStage()
        case .catching: CatchStage()
        case .find: FindStage()
        default: EmptyView()
        }
    }

    private func scene(_ examples: [Example], follows: Bool = true) -> some View {
        SpokenShow(examples: examples, follows: follows, quoteSize: 21) { result in
            Sheet { result.frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading) }
        }.padding(34)
    }
}

let unloadTimes = [(1, "1 min"), (10, "10 min"), (60, "1 hour"), (0, "Never")]

private struct Hello: View {
    let start: () -> Void
    @State private var shows = false
    var body: some View {
        ZStack {
            Sky()
            VStack(spacing: 0) {
                QuoteShow(examples: Scenes.hello, type: 54).frame(height: 350)
                VStack(spacing: 13) {
                    Text("You mutter, it gets typed!").font(brand(46)).tracking(-1.3)
                    Text("Hold \(Settings.shared.choices.talkKey.words) in any app and talk. iMutter types it when you pause, and fixes it when you change your mind.").font(.system(size: 16.5)).lineSpacing(3).multilineTextAlignment(.center).frame(maxWidth: 480).foregroundStyle(faint)
                    Button("Get started", action: start).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 13)
                }.foregroundStyle(deep).opacity(shows ? 1 : 0).offset(y: shows ? 0 : 18).blur(radius: shows ? 0 : 8)
            }.padding(.bottom, 26)
        }.onAppear { withAnimation(.smooth(duration: 1).delay(0.55)) { shows = true } }
    }
}

/// The first page for someone who updated.
private struct News: View {
    let start: () -> Void, skip: () -> Void
    @State private var shows = false
    var body: some View {
        ZStack {
            Sky()
            VStack(spacing: 0) {
                AssistantStage(isShort: true).frame(height: 330)
                VStack(spacing: 13) {
                    Text("iMutter got an update!").font(brand(46)).tracking(-1.3)
                    Text("You have \(Updates.version) now. Want a quick look at what’s new?").font(.system(size: 16.5))
                    if let note = Settings.shared.historyNote { Text("Heads up: your history stays on your Mac for \(note). You can change that in Settings, under Privacy.").font(.system(size: 13.5)).opacity(0.7).multilineTextAlignment(.center).frame(maxWidth: 430) }
                    Button("Show me", action: start).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 13)
                    Button("Skip", action: skip).buttonStyle(.plain).font(.system(size: 14)).opacity(0.7).keyboardShortcut(.cancelAction)
                }.foregroundStyle(deep).opacity(shows ? 1 : 0).offset(y: shows ? 0 : 18).blur(radius: shows ? 0 : 8)
            }.padding(.bottom, 26)
        }.onAppear { withAnimation(.smooth(duration: 0.9).delay(0.35)) { shows = true } }
    }
}

private struct AllSet: View {
    let finish: () -> Void
    @State private var shows = false
    var body: some View {
        ZStack {
            Sky()
            VStack(spacing: 0) {
                QuoteShow(examples: Scenes.done, type: 58).frame(height: 330)
                VStack(spacing: 13) {
                    Text("You’re all set! Enjoy iMutter.").font(brand(46)).tracking(-1.3)
                    HStack(spacing: 8) { Text("Hold"); Keys(keys: Settings.shared.choices.talkKey.labels); Text("anywhere to start.") }.font(.system(size: 16.5))
                    Text("Settings is under the little black shape in your menu bar.").font(.system(size: 14.5)).opacity(0.8)
                    Button("Open Settings", action: finish).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 13)
                }.foregroundStyle(deep).opacity(shows ? 1 : 0).offset(y: shows ? 0 : 18).blur(radius: shows ? 0 : 8)
            }.padding(.bottom, 26)
        }.onAppear { withAnimation(.smooth(duration: 0.9).delay(0.35)) { shows = true } }
    }
}

private struct PermissionsStep<Heading: View>: View {
    let onlyMissing: Bool
    let heading: (String, String) -> Heading
    @State private var microphone = MicrophoneAccess.isAllowed
    @State private var typing = AX.isAllowed
    var body: some View {
        let done = microphone && typing
        heading(done ? "Ears and hands: ready" : onlyMissing ? "Allow iMutter again" : "Let it hear and type", done ? "iMutter can hear you and type for you." : onlyMissing ? "This can happen after an update. Just allow what’s missing." : "macOS checks with you before any app can do these.")
        VStack(spacing: 10) {
            row("Microphone", "To hear you. Sound never leaves this Mac.", "mic.fill", microphone) { Task { await MicrophoneAccess.request(); microphone = MicrophoneAccess.isAllowed; SetupWindow.shared.comeBack() } }
            row("Accessibility", "To notice your talk keys and type into your apps.", "keyboard.fill", typing) { DragCard.shared.show() }
        }
        .task {
            while !Task.isCancelled {
                let now = MicrophoneAccess.isAllowed
                if now != microphone { withAnimation(.spring(duration: 0.4)) { microphone = now }; if now { SetupWindow.shared.comeBack() } }
                if AX.isAllowed != typing { withAnimation(.spring(duration: 0.4)) { typing = AX.isAllowed }; if typing { DragCard.shared.hide(); SetupWindow.shared.comeBack() } }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }
    private func row(_ title: String, _ about: String, _ icon: String, _ done: Bool, _ allow: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 40, height: 40).background(markFill, in: .rect(cornerRadius: 11)).foregroundStyle(mark)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 15, weight: .semibold)); Text(about).font(.system(size: 13)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            if done { Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(accent).transition(.scale(scale: 0.3).combined(with: .opacity)).accessibilityLabel("Allowed") } else { Button("Allow", action: allow).buttonStyle(QuietButton(small: true)) }
        }.padding(15).background(card, in: .rect(cornerRadius: 14))
    }
}

/// Shows the drag into System Settings before the person has to do it.
private struct PermissionStage: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var phase = 0
    var body: some View {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        ZStack {
            Sheet {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Accessibility").font(.system(size: 16, weight: .semibold))
                    VStack(spacing: 0) {
                        ForEach(0..<2) { i in
                            HStack(spacing: 11) { RoundedRectangle(cornerRadius: 7).fill(deep.opacity(0.13)).frame(width: 28, height: 28); Capsule().fill(deep.opacity(0.13)).frame(width: i == 0 ? 92 : 66, height: 9); Spacer(); toggle(false) }.frame(height: 46)
                            Rectangle().fill(deep.opacity(0.08)).frame(height: 1)
                        }
                        HStack(spacing: 11) { if phase >= 2 { Image(nsImage: icon).resizable().frame(width: 32, height: 32).padding(.horizontal, -2); Text("iMutter").font(.system(size: 14, weight: .medium)); Spacer(); toggle(phase >= 3) } }.frame(maxWidth: .infinity).frame(height: 46)
                            .background(accent.opacity(phase == 1 ? 0.1 : 0), in: .rect(cornerRadius: 9))
                    }
                }.foregroundStyle(deep)
            }.padding(.horizontal, 40).offset(y: -52)
            Image(nsImage: icon).resizable().frame(width: 92, height: 92).shadow(color: .black.opacity(0.1), radius: 12, y: 8)
                .scaleEffect(phase >= 1 ? 0.5 : 1).offset(x: phase >= 1 ? -112 : 0, y: phase >= 1 ? 38 : 170).opacity(phase >= 2 ? 0 : 1)
        }
        .task {
            if calm { phase = 3; return }
            while !Task.isCancelled {
                for (next, wait) in [(0, 1.3), (1, 1.0), (2, 0.5), (3, 2.4)] {
                    withAnimation(next == 1 ? .smooth(duration: 0.9) : .easeOut(duration: 0.25)) { phase = next }
                    try? await Task.sleep(for: .seconds(wait))
                    if Task.isCancelled { return }
                }
            }
        }.accessibilityElement().accessibilityLabel("iMutter’s icon being dragged into the Accessibility list")
    }
    private func toggle(_ on: Bool) -> some View { Capsule().fill(on ? accent : deep.opacity(0.18)).frame(width: 34, height: 20).overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(2.5) } }
}

private struct ModelsStep: View {
    @State private var d = Downloads.shared
    var body: some View {
        Card {
            Row(title: "Listening", about: "Parakeet, about 465 MB") { DownloadStatus(status: d.speech, get: d.getSpeech, cancel: d.cancelSpeech) }
            Row(title: "Understanding", about: "Gemma 4, 5.2 GB") { DownloadStatus(status: d.language, get: d.getLanguage, cancel: d.cancelLanguage) }
        }
        VStack(alignment: .leading, spacing: 10) {
            Label("Uses about 4 GB of memory while you talk, then gives it back.", systemImage: "memorychip")
            if LanguageModel.isSmallMac { Label("Your Mac has 8 GB of memory, so other apps may slow down while you talk. iMutter will free its memory after 1 minute instead of 10.", systemImage: "exclamationmark.triangle").foregroundStyle(ink) }
        }.font(.system(size: 13)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
        if d.canStart { Button(d.speech == .ready || d.language == .ready || d.isDownloading ? "Download the rest" : "Download both") { d.getAll() }.buttonStyle(MainButton()).padding(.top, 16) }
    }
}

private struct SendStage: View {
    let isOn: Bool
    var order = "press enter"
    @State private var sent = false
    var body: some View {
        VStack(spacing: 12) {
            Text("you coming?").foregroundStyle(deep).padding(.horizontal, 15).padding(.vertical, 10).background(leaf, in: .rect(cornerRadius: 19)).frame(maxWidth: .infinity, alignment: .leading)
            Text("be there in five").foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 10).background(accent, in: .rect(cornerRadius: 19)).frame(maxWidth: .infinity, alignment: .trailing).opacity(sent ? 1 : 0).scaleEffect(sent ? 1 : 0.8, anchor: .bottomTrailing)
            Spacer().frame(height: 60)
            Text("“Be there in five, \(Text(order).foregroundStyle(accent).bold())”").font(.system(size: 19, weight: .medium)).foregroundStyle(deep)
            Text(isOn ? (sent ? "Sent" : "Message") : "be there in five " + order).foregroundStyle(deep.opacity(isOn ? 0.55 : 1)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 11).background(leaf, in: .capsule)
        }.font(.system(size: 16)).padding(38)
            .task(id: isOn) { withAnimation { sent = false }; while !Task.isCancelled, isOn { try? await Task.sleep(for: .seconds(1.5)); withAnimation(.spring(duration: 0.4, bounce: 0.3)) { sent = true }; try? await Task.sleep(for: .seconds(2.6)); withAnimation(.easeOut(duration: 0.3)) { sent = false } } }
    }
}

// MARK: Practice

@MainActor @Observable
final class PracticeModel {
    static let tries = [("Say something", "I think we should get pizza tonight."), ("Change your mind", "Let’s meet Tuesday, wait, I meant Thursday."), ("Add an emoji", "That was so good, fire emoji.")]
    var at = 0
    var text = ""
    var finished: Set<Int> = []

    func begin() { Dictation.shared.catcher = { [weak self] new, final in
        guard let self else { return }
        withAnimation(.easeOut(duration: 0.15)) { self.text = new }
        if final, !new.isEmpty { withAnimation(.spring(duration: 0.4)) { _ = self.finished.insert(self.at) } }
    } }
    func end() { Dictation.shared.catcher = nil }
    func pick(_ i: Int) { at = i; text = "" }
}

private struct PracticeStep<Heading: View>: View {
    @Bindable var model: PracticeModel
    let heading: (String, String) -> Heading
    @State private var d = Dictation.shared
    @State private var settings = Settings.shared
    var body: some View {
        @Bindable var settings = settings
        heading("Your turn", "Hold \(settings.choices.talkKey.words), read the line out loud, then let go.")
        KeysCard(c: $settings.choices, isShort: true)
        VStack(spacing: 7) {
            ForEach(PracticeModel.tries.indices, id: \.self) { i in
                let isOn = model.at == i, isDone = model.finished.contains(i)
                Button { withAnimation(.easeOut(duration: 0.2)) { model.pick(i) } } label: {
                    HStack(spacing: 11) {
                        Image(systemName: isDone ? "checkmark.circle.fill" : ["quote.opening", "arrow.triangle.2.circlepath", "face.smiling"][i]).foregroundStyle(isDone ? accent : isOn ? mark : faint).frame(width: 22)
                        Text(PracticeModel.tries[i].0).fontWeight(isOn ? .semibold : .regular)
                        Spacer()
                    }.padding(.horizontal, 14).frame(height: 42).background(isOn ? card : .clear, in: .rect(cornerRadius: 12)).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }.padding(.top, 18)
        if !Downloads.shared.isReady { note(Downloads.shared.isDownloading ? "The models are still downloading, so this won’t work yet." : "The models aren’t downloaded yet, so this won’t work. Go back to get them.") } else if !MicrophoneAccess.isAllowed { note("Allow the microphone first, back at the start.") } else if !AX.isAllowed { note("The keys need Accessibility. Until then, hold the ones on the right with your mouse.") } else if case .error = d.state, let notice = d.notice { note(notice.text) }
    }
    private func note(_ s: String) -> some View { Label(s, systemImage: "info.circle").font(.system(size: 13)).foregroundStyle(faint).padding(.top, 14) }
}

private struct PracticeStage: View {
    let model: PracticeModel
    @State private var d = Dictation.shared
    @State private var settings = Settings.shared
    var body: some View {
        let on = d.state == .listening
        VStack(alignment: .leading, spacing: 22) {
            Text("“\(PracticeModel.tries[model.at].1)”").font(.system(size: 23, weight: .semibold)).tracking(-0.3).foregroundStyle(deep).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            Sheet {
                Text(model.text.isEmpty ? (on ? "Listening…" : "Your words show up here") : model.text).font(.system(size: 23, weight: .medium)).tracking(-0.3).foregroundStyle(model.text.isEmpty ? deep.opacity(0.62) : deep).frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
            }
            VStack(spacing: 14) {
                HStack(spacing: 9) { ForEach(settings.choices.talkKey.labels, id: \.self) { Keycap(label: $0.lowercased(), wide: $0 == "Space", isDown: on) } }
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !d.isActive { d.start() } }.onEnded { _ in d.stop() })
                    .accessibilityElement().accessibilityLabel("Hold to talk").accessibilityAddTraits(.isButton)
                Text(on ? "Let go to finish" : d.state == .thinking ? "Fixing it up…" : model.finished.contains(model.at) ? "Nice. Try another?" : "Hold to talk").font(.system(size: 14, weight: .medium)).foregroundStyle(deep)
            }.frame(maxWidth: .infinity)
        }.padding(34)
    }
}

// MARK: Finding Settings

private struct FindStep: View {
    @State private var found = false
    var body: some View {
        VStack(spacing: 10) {
            row(found ? "checkmark.circle.fill" : "cursorarrow.click", found ? "You found it!" : "Try it now", found ? "It’s always there while iMutter is on." : "Click the real one at the top of your screen.", isDone: found)
            row("arrow.up.forward.app", "Can’t see it?", "Open iMutter again from your Applications folder, and Settings pops up.")
        }
        .onAppear { MenuBar.shared.onOpen = { withAnimation(.spring(duration: 0.4)) { found = true } } }
        .onDisappear { MenuBar.shared.onOpen = nil }
    }
    private func row(_ icon: String, _ title: String, _ about: String, isDone: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: isDone ? 22 : 17)).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 40).background(markFill, in: .rect(cornerRadius: 11)).foregroundStyle(isDone ? accent : mark)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 15, weight: .semibold)); Text(about).font(.system(size: 13)).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
        }.padding(15).background(card, in: .rect(cornerRadius: 14)).accessibilityElement(children: .combine)
    }
}

/// A little menu bar, where the mouse clicks the icon and then Settings.
private struct ClickLesson: View {
    private let lesson = SetupWindow.shared.lesson
    var body: some View {
        Card {
            HStack(spacing: 13) {
                Image(systemName: lesson.isDone ? "checkmark" : "cursorarrow.click").font(.system(size: 16, weight: .medium)).foregroundStyle(lesson.isDone ? leaf : ink).contentTransition(.symbolEffect(.replace))
                    .frame(width: 38, height: 38).background(lesson.isDone ? ink : markFill, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(lesson.isDone ? "You got it!" : "Try it now").font(.system(size: 14.5, weight: .medium))
                    Text(lesson.isDone ? "Next time, that opens Settings." : "The real one is on the side of your screen. Click it!").font(.system(size: 13)).foregroundStyle(faint)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 15).padding(.vertical, 13)
        }.animation(.smooth(duration: 0.3), value: lesson.isDone).onAppear { lesson.isDone = false }
    }
}

/// The mouse goes to the black shape, clicks it, and a window opens.
private struct ClickStage: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    /// 0: away, 1: on it, 2: clicking, 3: open.
    @State private var phase = 0
    var body: some View {
        GeometryReader { g in
            let isOver = phase == 1 || phase == 2
            ZStack {
                EdgeCard(size: 46, text: "See you Thursday.", showsEnd: true, top: g.size.height * 0.2, widest: 170, level: { let n = CACurrentMediaTime(); return 0.4 + 0.3 * sin(n * 5.1) * sin(n * 2.3) }, isOver: isOver)
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 9) { ForEach(0..<5) { i in Capsule().fill(.white.opacity(i == 0 ? 1 : 0.4)).frame(width: 40, height: 5) }; Spacer(minLength: 0) }.padding(16).frame(width: 74, alignment: .leading).background(.black)
                    VStack(alignment: .leading, spacing: 11) {
                        Text("General").font(brand(20)).foregroundStyle(deep)
                        RoundedRectangle(cornerRadius: 8).fill(deep.opacity(0.08)).frame(height: 48)
                        Capsule().fill(deep.opacity(0.14)).frame(height: 7)
                        Capsule().fill(deep.opacity(0.14)).frame(width: 90, height: 7)
                        Spacer(minLength: 0)
                    }.padding(16).background(leaf)
                }.frame(width: g.size.width * 0.72, height: 190).clipShape(.rect(cornerRadius: 14)).shadow(color: .black.opacity(0.14), radius: 22, y: 10)
                    .scaleEffect(phase == 3 ? 1 : 0.92).opacity(phase == 3 ? 1 : 0).position(x: g.size.width * 0.46, y: g.size.height * 0.67)
                Image(systemName: isOver ? "hand.point.up.left.fill" : "cursorarrow").font(.system(size: 27, weight: .medium)).foregroundStyle(isOver ? .white : deep)
                    .shadow(color: isOver ? .black : leaf, radius: 0.8).shadow(color: isOver ? .black : leaf, radius: 0.8)
                    .scaleEffect(phase == 2 ? 0.8 : 1).position(x: phase == 0 ? g.size.width * 0.3 : g.size.width - 58, y: phase == 0 ? g.size.height * 0.85 : g.size.height * 0.2 + 84)
            }
        }
        .task {
            if calm { phase = 1; return }
            while !Task.isCancelled {
                for (next, wait) in [(0, 0.9), (1, 1.5), (2, 0.22), (3, 2.2)] {
                    withAnimation(next < 2 ? .smooth(duration: 0.8) : .spring(duration: 0.35, bounce: 0.15)) { phase = next }
                    try? await Task.sleep(for: .seconds(wait))
                    if Task.isCancelled { return }
                }
            }
        }.accessibilityElement().accessibilityLabel("The mouse clicking the black shape, and iMutter opening")
    }
}

/// A Mac starting up, and iMutter showing up in its menu bar, or not.
private struct LoginStage: View {
    var isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    /// 0: starting, 1: loaded, 2: on, 3: iMutter's there.
    @State private var phase = 0
    var body: some View {
        ZStack {
            VStack(spacing: 26) {
                Image(systemName: "apple.logo").font(.system(size: 64)).foregroundStyle(deep)
                Capsule().fill(deep.opacity(0.14)).frame(width: 150, height: 6).overlay(alignment: .leading) { Capsule().fill(deep).frame(width: phase == 0 ? 6 : 150) }
            }.opacity(phase < 2 ? 1 : 0)
            HStack(spacing: 17) {
                Image(systemName: "apple.logo"); Spacer()
                if phase == 3, isOn { Image(nsImage: MenuBar.icon()).resizable().frame(width: 23, height: 23).transition(.scale(scale: 0.3).combined(with: .opacity)) }
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("9:41").fontWeight(.medium).monospacedDigit()
            }.font(.system(size: 16)).foregroundStyle(deep).padding(.horizontal, 18).frame(height: 44).background(leaf, in: .rect(cornerRadius: 14))
                .padding(28).padding(.top, 74).frame(maxHeight: .infinity, alignment: .top).opacity(phase < 2 ? 0 : 1).offset(y: phase < 2 ? -14 : 0)
        }
        .task {
            if calm { phase = 3; return }
            while !Task.isCancelled {
                phase = 0
                for (next, wait) in [(1, 1.5), (2, 0.8), (3, 3.2)] {
                    if next == 1 { try? await Task.sleep(for: .seconds(0.4)) }
                    withAnimation(next == 1 ? .easeInOut(duration: 1.2) : next == 2 ? .smooth(duration: 0.5) : .spring(duration: 0.45, bounce: 0.35)) { phase = next }
                    try? await Task.sleep(for: .seconds(wait))
                    if Task.isCancelled { return }
                }
            }
        }.accessibilityElement().accessibilityLabel(isOn ? "A Mac starting, with iMutter in its menu bar" : "A Mac starting, without iMutter")
    }
}

/// A video gets dragged to the black shape, and turns into words.
private struct CatchStage: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    /// 0: resting, 1: at the side, 2: let go, 3: written down.
    @State private var phase = 0
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, isHeld = phase == 1
            ZStack {
                EdgeCard(isOn: isHeld, size: 46, text: "Drop it to transcribe", top: h * 0.2, widest: 170, level: { 0.12 }, isOver: isHeld)
                VStack(alignment: .leading, spacing: 11) {
                    Text("Transcribe").font(brand(20)).foregroundStyle(deep)
                    ForEach([1, 0.92, 0.97, 0.6], id: \.self) { f in Capsule().fill(deep.opacity(0.16)).frame(width: w * 0.58 * f, height: 7).scaleEffect(x: phase == 3 ? 1 : 0, anchor: .leading) }
                }.padding(20).frame(width: w * 0.72, height: 150, alignment: .topLeading).background(leaf, in: .rect(cornerRadius: 14)).shadow(color: .black.opacity(0.14), radius: 22, y: 10)
                    .scaleEffect(phase == 3 ? 1 : 0.92).opacity(phase == 3 ? 1 : 0).position(x: w * 0.46, y: h * 0.7)
                Image(systemName: "play.fill").font(.system(size: 21)).foregroundStyle(leaf).frame(width: 84, height: 58).background(deep.opacity(0.82), in: .rect(cornerRadius: 11))
                    .overlay(alignment: .bottomTrailing) { Image(systemName: "cursorarrow").font(.system(size: 27, weight: .medium)).foregroundStyle(deep).shadow(color: leaf, radius: 0.8).shadow(color: leaf, radius: 0.8).offset(x: 8, y: 14) }
                    .scaleEffect(phase >= 2 ? 0.5 : isHeld ? 0.85 : 1).opacity(phase >= 2 ? 0 : 1)
                    .position(x: phase == 0 ? w * 0.3 : w - 96, y: phase == 0 ? h * 0.62 : h * 0.2 + 122)
            }
        }
        .task {
            if calm { phase = 1; return }
            while !Task.isCancelled {
                for (next, wait) in [(0, 1.0), (1, 1.9), (2, 0.35), (3, 2.6)] {
                    withAnimation(next < 2 ? .smooth(duration: 0.9) : .spring(duration: 0.4, bounce: 0.12)) { phase = next }
                    try? await Task.sleep(for: .seconds(wait))
                    if Task.isCancelled { return }
                }
            }
        }.accessibilityElement().accessibilityLabel("A video being dragged to the black shape and turning into text")
    }
}

private struct FindStage: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    /// 0: away, 1: on the icon, 2: the menu is open, 3: on Settings, 4: clicked.
    @State private var phase = 0
    var body: some View {
        let isOpen = phase >= 2
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 17) {
                Spacer()
                Image(nsImage: MenuBar.icon()).resizable().frame(width: 23, height: 23)
                    .frame(width: 38, height: 30).background(deep.opacity(isOpen ? 0.12 : 0), in: .rect(cornerRadius: 8))
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("9:41").fontWeight(.medium).monospacedDigit()
            }.font(.system(size: 16)).foregroundStyle(deep).padding(.horizontal, 18).frame(height: 44).background(leaf, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 3) {
                item("Microphone", "mic"); item("Writing style", "pencil"); item("Recent", "clock")
                Rectangle().fill(deep.opacity(0.1)).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 4)
                item("Settings…", "gearshape", isOn: phase >= 3)
                item("Quit iMutter", "xmark.circle")
            }.padding(7).frame(width: 226).background(leaf, in: .rect(cornerRadius: 14)).shadow(color: .black.opacity(0.1), radius: 20, y: 10)
                .scaleEffect(isOpen ? 1 : 0.94, anchor: .top).opacity(isOpen ? 1 : 0).padding(.top, 52).padding(.trailing, 66)
            Image(systemName: "cursorarrow").font(.system(size: 27, weight: .medium)).foregroundStyle(deep).shadow(color: leaf, radius: 0.8).shadow(color: leaf, radius: 0.8).shadow(color: .black.opacity(0.1), radius: 3, y: 2)
                .scaleEffect(phase == 2 || phase == 4 ? 0.84 : 1).offset(x: phase == 0 ? -250 : phase < 3 ? -147 : -168, y: phase == 0 ? 330 : phase < 3 ? 22 : 196)
        }.frame(maxHeight: .infinity, alignment: .top).padding(28).padding(.top, 74)
        .task {
            if calm { phase = 3; return }
            while !Task.isCancelled {
                for (next, wait) in [(0, 0.9), (1, 1.0), (2, 0.7), (3, 1.1), (4, 1.5)] {
                    withAnimation(next == 1 || next == 3 ? .smooth(duration: 0.8) : .easeOut(duration: 0.2)) { phase = next }
                    try? await Task.sleep(for: .seconds(wait))
                    if Task.isCancelled { return }
                }
            }
        }.accessibilityElement().accessibilityLabel("iMutter’s icon in the menu bar being clicked, and then Settings in its menu")
    }
    private func item(_ title: String, _ icon: String, isOn: Bool = false) -> some View {
        HStack(spacing: 10) { Image(systemName: icon).frame(width: 20); Text(title); Spacer() }.font(.system(size: 14.5)).foregroundStyle(isOn ? leaf : deep).padding(.horizontal, 10).frame(height: 32).background(isOn ? deep : .clear, in: .rect(cornerRadius: 8))
    }
}

/// The card that floats beside System Settings, with an icon to drag into the Accessibility list.
@MainActor
final class DragCard {
    static let shared = DragCard()
    @Observable final class Model { var isDragging = false; var isShown = false; var arrow = "arrow.up" }
    let model = Model()
    private var panel: NSPanel?
    private var timer: Timer?
    private var target = CGPoint.zero, settings: CGWindowID?, ticks = 0, since = Date()
    private static let size = CGSize(width: 366, height: 166)

    func show() {
        MicrophoneAccess.openSettings("Privacy_Accessibility")
        begin()
    }

    /// `evenIfAllowed` is for checks.
    func begin(evenIfAllowed: Bool = false) {
        if panel == nil {
            let p = Overlay.panel()
            p.level = .floating
            p.setContentSize(Self.size)
            p.contentView = NSHostingView(rootView: DragCardView(model: model) { [weak self] in self?.hide() })
            panel = p
        }
        (ticks, since) = (0, Date())
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in MainActor.assumeIsolated { self.follow(evenIfAllowed) } }
        // Keeps going while something's being dragged.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        guard model.isShown else { return }
        model.isShown = false
        model.isDragging = false
        Task { try? await Task.sleep(for: .milliseconds(260)); if !model.isShown { panel?.orderOut(nil) } }
    }

    private func follow(_ evenIfAllowed: Bool) {
        guard let panel else { return }
        ticks += 1
        if ticks % 15 == 0 {
            if AX.isAllowed, !evenIfAllowed { return hide() }
            findSettings()
        }
        // Nothing moves while the icon's in someone's hand.
        guard !model.isDragging else { return }
        let window = frame()
        // Waits for System Settings, so it doesn't start somewhere else and jump.
        guard window != nil || Date().timeIntervalSince(since) > 2.5 else { if ticks == 1 { findSettings() }; return }
        aim(at: window)
        guard model.isShown else {
            panel.setFrameOrigin(target)
            panel.orderFrontRegardless()
            model.isShown = true
            return
        }
        let now = panel.frame.origin, x = target.x - now.x, y = target.y - now.y
        if abs(x) + abs(y) < 0.6 { if now != target { panel.setFrameOrigin(target) } } else { panel.setFrameOrigin(.init(x: now.x + x * 0.28, y: now.y + y * 0.28)) }
    }

    private func findSettings() {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        settings = windows.first { $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }?[kCGWindowNumber as String] as? CGWindowID
    }

    /// Where System Settings is. Only asks about that one window, so it can be done all the time.
    private func frame() -> CGRect? {
        guard let settings, let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, settings) as? [[String: Any]])?.first, info[kCGWindowIsOnscreen as String] as? Bool == true else { return nil }
        return (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    /// Below System Settings, or next to it if there's no room, so it doesn't cover the list.
    private func aim(at window: CGRect?) {
        guard let main = NSScreen.screens.first else { return }
        guard let window else { target = .init(x: main.visibleFrame.midX - Self.size.width / 2, y: main.visibleFrame.minY + 60); return }
        let f = CGRect(x: window.minX, y: main.frame.maxY - window.maxY, width: window.width, height: window.height)
        let area = (NSScreen.screens.first { $0.frame.contains(.init(x: f.midX, y: f.midY)) } ?? main).visibleFrame
        // The card has 24 points of nothing around it, for its shadow.
        let edge: CGFloat = 24, gap: CGFloat = 12, wide = Self.size.width - 2 * edge, tall = Self.size.height - 2 * edge
        let middle = min(max(f.midY - Self.size.height / 2, area.minY - edge), area.maxY - Self.size.height + edge)
        var arrow = "arrow.up"
        if f.minY - gap - tall >= area.minY { target = .init(x: min(max(f.midX - 60, area.minX - edge), area.maxX - Self.size.width + edge), y: f.minY - gap - tall - edge) }
        else if f.maxX + gap + wide <= area.maxX { target = .init(x: f.maxX + gap - edge, y: middle); arrow = "arrow.left" }
        else if f.minX - gap - wide >= area.minX { target = .init(x: f.minX - gap - wide - edge, y: middle); arrow = "arrow.right" }
        else { target = .init(x: min(f.midX - 60, area.maxX - Self.size.width + edge), y: area.minY + 4 - edge) }
        if model.arrow != arrow { model.arrow = arrow }
    }

    /// For checks: where it is, with the top as zero.
    var place: CGRect? { panel.map { .init(x: $0.frame.minX, y: NSScreen.screens[0].frame.maxY - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) } }
}

private struct DragCardView: View {
    let model: DragCard.Model
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        HStack(spacing: 16) {
            DragIcon(model: model).frame(width: 72, height: 72).opacity(model.isDragging ? 0.25 : 1).background { RoundedRectangle(cornerRadius: 17).strokeBorder(faint.opacity(model.isDragging ? 0.6 : 0), style: .init(lineWidth: 1.5, dash: [5, 4])).padding(5) }
            VStack(alignment: .leading, spacing: 4) {
                Label(model.isDragging ? "Drop it in the list" : "Drag this into the list", systemImage: model.arrow).font(.system(size: 15, weight: .semibold)).contentTransition(.opacity)
                Text("If iMutter is already there, just turn its switch on.").font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).frame(width: 318, height: 118).background(paper, in: .rect(cornerRadius: 22)).shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .overlay(alignment: .topTrailing) { Button("Close", systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).padding(12) }
        .padding(24)
        .scaleEffect(model.isShown || calm ? 1 : 0.94).opacity(model.isShown ? 1 : 0)
        .animation(.spring(duration: 0.38, bounce: 0.18), value: model.isShown)
        .animation(.smooth(duration: 0.18), value: model.isDragging)
    }
}

/// The app's own icon, which can be dragged like a file.
private struct DragIcon: NSViewRepresentable {
    let model: DragCard.Model
    final class Source: NSImageView, NSDraggingSource {
        var onDrag: (Bool) -> Void = { _ in }
        private var from: NSPoint?
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { [.copy, .link, .generic] }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { onDrag(false) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) { from = event.locationInWindow; NSCursor.closedHand.set() }
        override func mouseUp(with event: NSEvent) { from = nil; NSCursor.openHand.set() }
        override func mouseDragged(with event: NSEvent) {
            // One drag for each press, once it's really moving.
            guard let from, hypot(event.locationInWindow.x - from.x, event.locationInWindow.y - from.y) > 2 else { return }
            self.from = nil
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self).animatesToStartingPositionsOnCancelOrFail = true
            onDrag(true)
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(.init(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self))
        }
        // System Settings is in front here, so the pointer has to be asked for.
        override func mouseEntered(with event: NSEvent) { Pointer.allow(); NSCursor.openHand.set() }
        override func mouseMoved(with event: NSEvent) { NSCursor.openHand.set() }
        override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
    }
    /// Drawn once at the size it's shown. The file's icon has every size in it, which makes picking it up slow.
    private static let picture: NSImage = {
        let side = 72, icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath), image = NSImage(size: .init(width: side, height: side))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side * 2, pixelsHigh: side * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return icon }
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: .init(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(rep)
        return image
    }()
    func makeNSView(context: Context) -> Source {
        let v = Source()
        v.image = Self.picture
        v.imageScaling = .scaleProportionallyUpOrDown
        v.toolTip = "Drag me into the Accessibility list"
        v.onDrag = { [model] in model.isDragging = $0 }
        return v
    }
    func updateNSView(_ v: Source, context: Context) {}
    func sizeThatFits(_ p: ProposedViewSize, nsView: Source, context: Context) -> CGSize? { .init(width: 72, height: 72) }
}
