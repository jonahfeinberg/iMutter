import SwiftUI

/// The first-launch guide. Also shown with only the permission page when one goes missing.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    static let shared = SetupWindow()
    enum Step: Int, CaseIterable { case hello, update, permissions, models, timing, cleanup, edits, style, shorthand, sounds, music, bubble, sending, orders, privacy, practice, find, done }
    private var window: NSWindow?
    /// The page that's showing.
    fileprivate(set) var step = Step.hello

    /// The page that teaches where Settings is.
    var isTeachingSettings: Bool { step == .find && window?.isVisible == true }

    func close() { window?.close() }

    func show(onlyMissing: Bool = false, step: Step = .hello) {
        if let window, window.isVisible { Windows.shared.show(window); return }
        if !onlyMissing { Updates.shared.check(quietly: true) }
        let view = SetupView(onlyMissing: onlyMissing, step: onlyMissing ? .permissions : step) { [weak self] in self?.close() }
        let made = appWindow("Set up iMutter", size: .init(width: 960, height: 640), resizes: false, view)
        made.delegate = self
        window = made
        Windows.shared.show(made)
    }

    /// Back in front after a macOS permission popup or System Settings.
    func comeBack() { if let window, window.isVisible { Windows.shared.front(window) } }

    func windowWillClose(_ notification: Notification) { Overlay.shared.isPreviewing = false; DragCard.shared.hide(); Dictation.shared.catcher = nil }
}

private struct SetupView: View {
    typealias Step = SetupWindow.Step
    let onlyMissing: Bool
    @State var step: Step
    let close: () -> Void
    @State private var settings = Settings.shared
    @State private var updates = Updates.shared
    @State private var goesBack = false
    @State private var style = "Texting"
    @State private var playedAt: Date?
    @State private var practice = PracticeModel()

    var body: some View {
        ZStack {
            if step == .hello { Hello { Task { await updates.settle(); if step == .hello { go(1) } } }.transition(.opacity) } else if step == .done { AllSet { settings.choices.didSetup = true; close(); SettingsWindow.shared.show(.general) }.transition(.opacity) } else {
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
        .onChange(of: step, initial: true) { SetupWindow.shared.step = step; Overlay.shared.isPreviewing = step == .bubble }
        .onChange(of: step) { if step == .practice { practice.begin() } else { practice.end() } }
        .onAppear { if step == .practice { practice.begin() } }
        .onDisappear { practice.end() }
    }

    private var steps: [Step] { Step.allCases.filter { $0 == step || ($0 != .models || !Downloads.shared.isReady) && ($0 != .update || updates.found != nil) } }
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
                    Capsule().fill(line).overlay(alignment: .leading) { Capsule().fill(accent).frame(width: g.size.width * Double(steps.firstIndex(of: step) ?? 0) / Double(steps.count - 1)) }
                }.frame(height: 4).accessibilityElement().accessibilityLabel("Step \(steps.firstIndex(of: step) ?? 0) of \(steps.count - 1)")
            }
            HStack(spacing: 10) {
                if onlyMissing { Spacer(); Button("Done", action: close).buttonStyle(MainButton()).keyboardShortcut(.defaultAction) } else {
                    Button("Back") { go(-1) }.buttonStyle(QuietButton()).disabled(step == .update && updates.isBusy)
                    Spacer()
                    if step.rawValue >= Step.timing.rawValue, step.rawValue < Step.practice.rawValue { Button("Keep the rest as is") { goesBack = false; withAnimation(.smooth(duration: 0.5)) { step = .practice } }.buttonStyle(.plain).foregroundStyle(faint).padding(.trailing, 8) }
                    if step == .update {
                        Button("Skip") { go(1) }.buttonStyle(.plain).foregroundStyle(faint).padding(.trailing, 8).disabled(updates.isBusy)
                        Button(updates.isBusy ? "Updating…" : updates.failed ? "Try again" : "Update") { updates.install() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(updates.isBusy)
                    } else { Button(step == .find ? "Finish" : "Continue") { go(1) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
                }
            }
        }.padding(.horizontal, 40).padding(.bottom, 30).padding(.top, 12)
    }

    private func heading(_ title: String, _ about: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 30, weight: .bold)).tracking(-0.7).fixedSize(horizontal: false, vertical: true)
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
                heading("Quiet the music?", "If a song is playing out loud, iMutter can hear the lyrics too.")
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
                heading("Tell it what to do", "Say “new tab”, “go to Chrome” or “go to the tab about pizza”, and it happens. In the middle of a sentence, they’re just words. If you didn’t mean it, say “no no, type it”.")
                Card { Switch("Do things when I ask", "Tabs, windows, scrolling and opening apps.", on: c.doesOrders) }
            case .privacy:
                heading("It stays with you", "What you say never leaves this Mac. Choose what iMutter keeps here.")
                Card {
                    Pick("Remember what I said", "So you can copy it again from the menu bar.", c.history)
                    Pick("Free up memory", "Gives back about 3 GB when you’re not talking. The next use takes a moment longer.", c.unloadMinutes, unloadTimes)
                    MicrophonePick(c: c)
                }
            case .practice: PracticeStep(model: practice, heading: heading)
            case .find:
                heading("Where did it go?", "iMutter hides in your menu bar, at the top of your screen. Click the little i, then Settings, to change anything.")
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
        case .music: MusicStage(isOn: c.pausesMusic)
        case .bubble: DesktopStage(side: $settings.choices.side, size: c.bubbleSize).opacity(c.showsBubble ? 1 : 0.55).frame(height: 300).padding(28)
        case .sending: SendStage(isOn: c.pressesEnter || c.sendIt, order: c.sendIt || !c.pressesEnter ? "send it" : "press enter")
        case .orders: OrderShow(isOn: c.doesOrders)
        case .privacy: QuoteShow(examples: Scenes.privacy, type: 48)
        case .practice: PracticeStage(model: practice)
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
                    Text("You mutter, it gets typed!").font(.system(size: 42, weight: .bold)).tracking(-1.2)
                    Text("Hold \(Settings.shared.choices.talkKey.words) in any app and talk. iMutter types it when you pause, and fixes it when you change your mind.").font(.system(size: 16.5)).lineSpacing(3).multilineTextAlignment(.center).frame(maxWidth: 480).opacity(0.85)
                    Button("Get started", action: start).buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 13)
                }.foregroundStyle(deep).opacity(shows ? 1 : 0).offset(y: shows ? 0 : 18).blur(radius: shows ? 0 : 8)
            }.padding(.bottom, 26)
        }.onAppear { withAnimation(.smooth(duration: 1).delay(0.55)) { shows = true } }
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
                    Text("You’re all set! Enjoy iMutter.").font(.system(size: 42, weight: .bold)).tracking(-1.2)
                    HStack(spacing: 8) { Text("Hold"); Keys(keys: Settings.shared.choices.talkKey.labels); Text("anywhere to start.") }.font(.system(size: 16.5))
                    Text("Settings is under the little i in your menu bar.").font(.system(size: 14.5)).opacity(0.8)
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
            Image(nsImage: icon).resizable().frame(width: 92, height: 92).shadow(color: deep.opacity(0.25), radius: 12, y: 8)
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
            Text("you coming?").foregroundStyle(deep).padding(.horizontal, 15).padding(.vertical, 10).background(.white, in: .rect(cornerRadius: 19)).frame(maxWidth: .infinity, alignment: .leading)
            Text("be there in five").foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 10).background(accent, in: .rect(cornerRadius: 19)).frame(maxWidth: .infinity, alignment: .trailing).opacity(sent ? 1 : 0).scaleEffect(sent ? 1 : 0.8, anchor: .bottomTrailing)
            Spacer().frame(height: 60)
            Text("“Be there in five, \(Text(order).foregroundStyle(accent).bold())”").font(.system(size: 19, weight: .medium)).foregroundStyle(deep)
            Text(isOn ? (sent ? "Sent" : "Message") : "be there in five " + order).foregroundStyle(deep.opacity(isOn ? 0.55 : 1)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 11).background(.white, in: .capsule)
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
                    }.padding(.horizontal, 14).frame(height: 42).background(isOn ? accent.opacity(0.13) : .clear, in: .rect(cornerRadius: 12)).contentShape(.rect)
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
            row(found ? "checkmark.circle.fill" : "cursorarrow.click", found ? "You found it!" : "Try it now", found ? "It’s always there while iMutter is on." : "Click the real i at the top of your screen.", isDone: found)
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

/// A little menu bar, where the mouse clicks the i and then Settings.
private struct FindStage: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    /// 0: away, 1: on the i, 2: the menu is open, 3: on Settings, 4: clicked.
    @State private var phase = 0
    private static let logo = Bundle.main.url(forResource: "menubar", withExtension: "svg").flatMap { NSImage(contentsOf: $0) }.map { $0.isTemplate = true; return $0 }
    var body: some View {
        let isOpen = phase >= 2
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 17) {
                Spacer()
                Group { if let logo = Self.logo { Image(nsImage: logo).resizable().frame(width: 23, height: 23) } else { Image(systemName: "bubble") } }
                    .frame(width: 38, height: 30).background(accent.opacity(isOpen ? 0.2 : 0), in: .rect(cornerRadius: 8))
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("9:41").fontWeight(.medium).monospacedDigit()
            }.font(.system(size: 16)).foregroundStyle(deep).padding(.horizontal, 18).frame(height: 44).background(.white.opacity(0.72), in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 3) {
                item("Microphone", "mic"); item("Writing style", "pencil"); item("Recent", "clock")
                Rectangle().fill(deep.opacity(0.1)).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 4)
                item("Settings…", "gearshape", isOn: phase >= 3)
                item("Quit iMutter", "xmark.circle")
            }.padding(7).frame(width: 226).background(.white, in: .rect(cornerRadius: 14)).shadow(color: deep.opacity(0.18), radius: 20, y: 10)
                .scaleEffect(isOpen ? 1 : 0.94, anchor: .top).opacity(isOpen ? 1 : 0).padding(.top, 52).padding(.trailing, 66)
            Image(systemName: "cursorarrow").font(.system(size: 27, weight: .medium)).foregroundStyle(deep).shadow(color: .white, radius: 0.8).shadow(color: .white, radius: 0.8).shadow(color: deep.opacity(0.3), radius: 3, y: 2)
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
        }.accessibilityElement().accessibilityLabel("The i in the menu bar being clicked, and then Settings in its menu")
    }
    private func item(_ title: String, _ icon: String, isOn: Bool = false) -> some View {
        HStack(spacing: 10) { Image(systemName: icon).frame(width: 20); Text(title); Spacer() }.font(.system(size: 14.5)).foregroundStyle(isOn ? .white : deep).padding(.horizontal, 10).frame(height: 32).background(isOn ? accent : .clear, in: .rect(cornerRadius: 8))
    }
}

/// The card that floats beside System Settings, with an icon to drag into the Accessibility list.
@MainActor
final class DragCard {
    static let shared = DragCard()
    private var panel: NSPanel?
    private var timer: Timer?

    func show() {
        MicrophoneAccess.openSettings("Privacy_Accessibility")
        if panel == nil {
            let p = Overlay.panel()
            p.level = .floating
            p.setContentSize(.init(width: 366, height: 180))
            p.contentView = NSHostingView(rootView: DragCardView { [weak self] in self?.hide() })
            panel = p
        }
        place()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { AX.isAllowed ? self.hide() : self.place() } }
    }

    func hide() { timer?.invalidate(); timer = nil; panel?.orderOut(nil) }

    /// Stays just below System Settings, or in the middle until it opens.
    private func place() {
        guard let panel, let screen = NSScreen.screens.first else { return }
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let frame = windows.first { $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .flatMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        var spot = CGPoint(x: screen.visibleFrame.midX - 165, y: screen.visibleFrame.minY + 60)
        if let frame { spot = CGPoint(x: frame.midX - 60, y: max(screen.visibleFrame.minY + 4, screen.frame.height - frame.maxY - 130)) }
        panel.setFrameOrigin(spot)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

private struct DragCardView: View {
    let close: () -> Void
    var body: some View {
        HStack(spacing: 16) {
            DragIcon().frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Label("Drag this into the list", systemImage: "arrow.up").font(.system(size: 15, weight: .semibold))
                Text("If iMutter is already there, just turn its switch on.").font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).frame(width: 318, height: 118).background(paper, in: .rect(cornerRadius: 22)).shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .overlay(alignment: .topTrailing) { Button("Close", systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).padding(12) }
        .padding(24)
    }
}

/// The app's own icon, which can be dragged like a file.
private struct DragIcon: NSViewRepresentable {
    final class Source: NSImageView, NSDraggingSource {
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { [.copy, .link, .generic] }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }
    }
    func makeNSView(context: Context) -> Source {
        let v = Source()
        v.image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        v.imageScaling = .scaleProportionallyUpOrDown
        v.toolTip = "Drag me into the Accessibility list"
        return v
    }
    func updateNSView(_ v: Source, context: Context) {}
    func sizeThatFits(_ p: ProposedViewSize, nsView: Source, context: Context) -> CGSize? { .init(width: 72, height: 72) }
}
