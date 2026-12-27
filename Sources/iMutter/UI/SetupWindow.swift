import SwiftUI

/// The first-launch guide. Also shown with only the permission page when one goes missing.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    static let shared = SetupWindow()
    private var window: NSWindow?

    func close() { window?.close() }

    func show(onlyMissing: Bool = false, step: Int = 0) {
        if let window, window.isVisible { NSApp.activate(); window.makeKeyAndOrderFront(nil); return }
        window = glassWindow("Set up iMutter", size: .init(width: 600, height: 620), SetupView(onlyMissing: onlyMissing, first: step) { [weak self] in self?.window?.close() })
        window?.styleMask.remove(.resizable)
        window?.delegate = self
        window?.appearance = SettingsWindow.shared.look
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { DragCard.shared.hide(); Dictation.shared.catcher = nil }
}

private struct SetupView: View {
    let onlyMissing: Bool
    let first: Int
    let close: () -> Void
    enum Step: Int, CaseIterable { case hello, permissions, models, choices, style, practice }
    @State private var step = Step.hello
    @State private var settings = Settings.shared

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case .hello: Hello()
                    case .permissions: PermissionsStep(onlyMissing: onlyMissing)
                    case .models: ModelsStep()
                    case .choices: ChoicesStep(c: $settings.choices)
                    case .style:
                        heading("How do you type?", "Type each reply the way you really would. Skip this if you like the examples.")
                        StylesCard(c: $settings.choices)
                    case .practice: Practice()
                    }
                }.padding(.horizontal, 34).padding(.top, 44).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)
            }.id(step)
            HStack {
                if onlyMissing { Spacer(); Button("Done", action: close).buttonStyle(.glassProminent).tint(accent) } else {
                    Button("Back") { step = Step(rawValue: step.rawValue - 1)! }.buttonStyle(.glass).opacity(step == .hello ? 0 : 1).disabled(step == .hello)
                    Spacer()
                    HStack(spacing: 6) { ForEach(Step.allCases, id: \.self) { Circle().fill($0 == step ? accent : .primary.opacity(0.18)).frame(width: 7, height: 7) } }.accessibilityHidden(true)
                    Spacer()
                    if step == .practice { Button("Finish") { settings.choices.didSetup = true; close() }.buttonStyle(.glassProminent).tint(accent) } else {
                        Button(step == .hello ? "Get started" : "Continue") { step = Step(rawValue: step.rawValue + 1)! }.buttonStyle(.glassProminent).tint(accent).keyboardShortcut(.defaultAction)
                    }
                }
            }.controlSize(.large).padding(.horizontal, 24).padding(.vertical, 18)
        }.onAppear { step = onlyMissing ? .permissions : Step(rawValue: first) ?? .hello }
    }
}

private func heading(_ title: String, _ about: String) -> some View {
    VStack(alignment: .leading, spacing: 6) { Text(title).font(.system(size: 26, weight: .semibold)); Text(about).font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct Hello: View {
    var body: some View {
        VStack(spacing: 18) {
            BubblePreview(state: .listening, size: 110).padding(.top, 34)
            Text("Mutter, and it’s typed.").font(.system(size: 30, weight: .semibold))
            Text("Hold Fn and Space in any app and talk. iMutter types as you go and fixes it when you change your mind. Everything happens on this Mac.").font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 400)
        }.frame(maxWidth: .infinity)
    }
}

private struct PermissionsStep: View {
    let onlyMissing: Bool
    @State private var microphone = MicrophoneAccess.isAllowed
    @State private var typing = AX.isAllowed
    var body: some View {
        heading(onlyMissing && !(microphone && typing) ? "iMutter needs a permission back" : microphone && typing ? "You’re all set" : "Two permissions", microphone && typing ? "iMutter can hear you and type for you." : "macOS asks before any app can do these.")
        Card {
            row("Microphone", "To hear you. Sound never leaves this Mac.", "mic.fill", microphone) { Task { await MicrophoneAccess.request() } }
            row("Accessibility", "To notice Fn-Space and type into your apps.", "keyboard.fill", typing) { DragCard.shared.show() }
        }
        .task {
            while !Task.isCancelled {
                microphone = MicrophoneAccess.isAllowed
                if AX.isAllowed != typing { typing = AX.isAllowed; if typing { DragCard.shared.hide(); NSApp.activate() } }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }
    private func row(_ title: String, _ about: String, _ icon: String, _ done: Bool, _ allow: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 36, height: 36).background(accent.opacity(0.16), in: .rect(cornerRadius: 10)).foregroundStyle(accentText)
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.system(size: 15, weight: .medium)); Text(about).font(.system(size: 12.5)).foregroundStyle(.secondary) }
            Spacer()
            if done { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.green).accessibilityLabel("Allowed") } else { Button("Allow", action: allow).buttonStyle(.glassProminent).tint(accent) }
        }.padding(15)
    }
}

private struct ModelsStep: View {
    @State private var d = Downloads.shared
    var body: some View {
        heading("Get the models", "iMutter’s brain lives on your Mac, so it needs one big download. You can continue while it runs.")
        Card {
            Row(title: "Listening", about: "Parakeet, about 465 MB") { DownloadStatus(status: d.speech, get: d.getSpeech) }
            Row(title: "Understanding", about: "Gemma 4, 5.2 GB. Uses about 5.5 GB of memory while loaded.") { DownloadStatus(status: d.language, get: d.getLanguage) }
        }
        if !d.isReady { Button("Download both") { d.getAll() }.buttonStyle(.glassProminent).tint(accent) }
    }
}

private struct ChoicesStep: View {
    @Binding var c: Choices
    var body: some View {
        heading("Make it yours", "You can change all of this later in Settings.")
        Card(title: "Talking") {
            MicrophonePick(c: $c)
            Pick("Filler words", "um, uh, like, you know", $c.fillers)
            Switch("Think out loud", "Waits until you finish, then writes your final version. Slower.", on: $c.thinkOutLoud)
            Switch("Pause music while I talk", on: $c.pausesMusic)
            Pick("Sounds", $c.sounds).onChange(of: c.sounds) { Chime.play(.start) }
        }
        SendItCard(c: $c)
        Card(title: "Bubble") {
            Switch("Show the bubble", "While listening, thinking, or if something’s wrong.", on: $c.showsBubble)
            Pick("Glass", $c.bend)
            Pick("Where", $c.corner)
        }
        Card(title: "Privacy and memory") {
            Pick("Keep history", "Only on this Mac.", $c.history)
            Switch("Learn from my fixes", "If you correct a name by hand, iMutter remembers it.", on: $c.learnsFromFixes)
            Pick("Unload when idle", "Frees about 5.5 GB of memory.", $c.unloadMinutes, [(1, "After 1 minute"), (10, "After 10 minutes"), (60, "After 1 hour"), (0, "Never")])
        }
    }
}

private struct Practice: View {
    @State private var at = 0
    @State private var text = ""
    @State private var done = false
    @State private var d = Dictation.shared
    private let tries = [("Say something", "“I think we should get pizza tonight.”"), ("Now change your mind", "“Let’s meet Tuesday, wait, I meant Thursday.”"), ("Add an emoji", "“That was so good, fire emoji.”")]
    var body: some View {
        heading("Try it", "Hold Fn and Space, say this, then let go. Or hold the button.")
        VStack(alignment: .leading, spacing: 14) {
            Text(tries[at].0).font(.system(size: 13, weight: .semibold)).foregroundStyle(accentText)
            Text(tries[at].1).font(.system(size: 20, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Text(text.isEmpty ? "Your words show up here" : text).font(.system(size: 17)).foregroundStyle(text.isEmpty ? .secondary : .primary).frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading).padding(14).background(.background.opacity(0.5), in: .rect(cornerRadius: 14))
            HStack {
                Text(d.state == .listening ? "Let go to finish" : d.state == .thinking ? "Thinking…" : "Hold to talk").padding(.horizontal, 18).padding(.vertical, 9).foregroundStyle(.white).background(accent.opacity(d.state == .listening ? 0.7 : 1), in: .capsule)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !d.isActive { d.start() } }.onEnded { _ in d.stop() })
                    .accessibilityAddTraits(.isButton)
                Spacer()
                if done, at < tries.count - 1 { Button("Next one") { at += 1; text = ""; done = false }.buttonStyle(.glass).controlSize(.large) }
                if done, at == tries.count - 1 { Label("You’ve got it", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            }
            if !Downloads.shared.isReady { Text("The models are still downloading, so this won’t work yet.").font(.system(size: 12)).foregroundStyle(.secondary) }
            if !MicrophoneAccess.isAllowed { Text("Allow the microphone first (two pages back).").font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        .onAppear { d.catcher = { new, final in text = new; if final { done = !new.isEmpty } } }
        .onDisappear { d.catcher = nil }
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
            p.setContentSize(.init(width: 330, height: 150))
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
        .padding(16).frame(width: 318, height: 118).glassEffect(.regular, in: .rect(cornerRadius: 24))
        .overlay(alignment: .topTrailing) { Button("Close", systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).padding(12) }
        .padding(6)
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
