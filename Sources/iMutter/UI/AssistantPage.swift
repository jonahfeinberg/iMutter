import SwiftUI

/// Everything the assistant can do, the person's own commands, and the switch that turns it all off.
struct AssistantPage: View {
    @Binding var c: Choices
    var body: some View {
        Banner(height: 210) { AssistantStage(isOn: c.doesOrders, isShort: true) }
        Card { Switch("Assistant", c.doesOrders ? "Does things when that’s all you say. If you didn’t mean it, say “no no, type it”." : "Off. iMutter only types.", on: $c.doesOrders) }
        if c.doesOrders {
            CommandList(c: $c)
            VStack(alignment: .leading, spacing: 14) {
                Text("Things to say").font(brand(16, .semibold)).findable("Things to say")
                Grid(alignment: .topLeading, horizontalSpacing: 26, verticalSpacing: 11) {
                    ForEach(Self.things, id: \.0) { name, says in
                        GridRow { Text(name).fontWeight(.medium).fixedSize(); Text(says).foregroundStyle(faint).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
        }
    }
    static let things = [
        ("Search", "“Search for whale facts”, “open Chrome and search for shoes”, “search YouTube for guitar lessons”"),
        ("Math", "“What’s 18% of 42?”, then “what was that plus 5?”, then “type the answer”"),
        ("Timers", "“Set a pasta timer for 8 minutes”, “how much time is left?”, “stop the timer”"),
        ("Reminders", "“Remind me to call Mom at 5”, “remind me tomorrow morning to pack”"),
        ("Music", "“Pause”, “next song”, “turn it up”, “set the volume to 30%”"),
        ("Clicking", "Anything you can see: “press liked videos”, “press the like button”, “start the timer”"),
        ("Tabs and apps", "“New tab”, “go to the tab about pizza”, “open Notes”, “full screen”"),
        ("Videos", "“Transcribe the video I’m watching”, “stop transcribing”"),
    ]
}

private struct CommandList: View {
    @Binding var c: Choices
    @State private var open: UUID?
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your commands").font(brand(16, .semibold)).findable("Your commands")
                Spacer()
                if !c.commands.isEmpty { Button("New command", action: add) }
            }.padding(.leading, 2)
            if c.commands.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Say one thing, get a bunch done").font(.system(size: 15, weight: .medium))
                    Text("Like “homework time” opening your docs and pausing the music.").foregroundStyle(faint).font(.system(size: 13))
                    Button("Make one", action: add).buttonStyle(MainButton()).padding(.top, 9)
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(panel, in: .rect(cornerRadius: 15))
            }
            ForEach($c.commands) { $command in
                CommandCard(command: $command, others: c.commands, isOpen: open == command.id) { withAnimation(.smooth(duration: 0.3)) { open = open == command.id ? nil : command.id } } remove: { let id = command.id; withAnimation(.smooth(duration: 0.3)) { c.commands.removeAll { $0.id == id } } }
            }
        }
    }
    private func add() {
        let new = Command(say: c.commands.isEmpty ? "Homework time" : "", steps: c.commands.isEmpty ? [.init(kind: .site, what: "docs.google.com"), .init(kind: .order, what: "pause the music")] : [.init(kind: .app)])
        withAnimation(.smooth(duration: 0.3)) { c.commands.append(new); open = new.id }
    }
}

private struct CommandCard: View {
    @Binding var command: Command
    let others: [Command]
    let isOpen: Bool, toggle: () -> Void, remove: () -> Void
    @State private var problem = ""
    @State private var hovers = false
    private var warning: String {
        let said = Phrase.bare(command.say)
        if !said.isEmpty, others.contains(where: { $0.id != command.id && Phrase.bare($0.say) == said }) { return "Another command already uses these words." }
        if !said.isEmpty, said.count < 4 { return "Something longer is easier to hear right." }
        return problem
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(command.say.isEmpty ? "New command" : "“\(command.say)”").font(.system(size: 14.5, weight: .medium))
                        if !isOpen { Text(command.steps.map(title).joined(separator: ", ")).font(.system(size: 12.5)).foregroundStyle(faint).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(faint).rotationEffect(.degrees(isOpen ? 180 : 0))
                }.padding(.horizontal, 16).frame(minHeight: 52).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint(isOpen ? "Closes it" : "Opens it for changes")
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) { Text("When I say").foregroundStyle(faint).frame(width: 76, alignment: .leading); TextField("Homework time", text: $command.say).textFieldStyle(PlainField()) }
                    ForEach($command.steps) { $step in StepRow(step: $step, isFirst: command.steps.first?.id == step.id) { let id = step.id; command.steps.removeAll { $0.id == id } } }
                    if !warning.isEmpty { Text(warning).font(.system(size: 12.5)).foregroundStyle(warn) }
                    HStack(spacing: 8) {
                        Menu("Add a step") { ForEach(Command.Kind.allCases, id: \.self) { kind in Button(kind.rawValue) { command.steps.append(.init(kind: kind)) } } }.menuStyle(.button).buttonStyle(QuietButton(small: true)).fixedSize()
                        Button("Try it") { problem = ""; let now = command; Task { if let field = TypingField(), case .failed(let why) = await Actions.run([.custom(now)], field).result { problem = why } } }.disabled(!command.isReady)
                        Spacer()
                        Button("Delete", action: remove)
                    }.padding(.top, 4)
                }.padding(.horizontal, 16).padding(.bottom, 16)
            }
        }.background(panel, in: .rect(cornerRadius: 15)).clipShape(.rect(cornerRadius: 15))
    }
    private func title(_ s: Command.Step) -> String {
        let what = s.kind == .app ? (s.what as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") : s.what
        return what.isEmpty ? s.kind.rawValue : what
    }
}

private struct StepRow: View {
    @Binding var step: Command.Step
    let isFirst: Bool, remove: () -> Void
    @State private var shortcuts: [String] = []
    /// Nothing iMutter could do with that.
    private var isOff: Bool {
        let what = step.what.trimmingCharacters(in: .whitespaces)
        guard !what.isEmpty else { return false }
        return switch step.kind {
        case .site: Command.address(what) == nil
        case .order: Order.read(what, .init(apps: Actions.apps(), isBrowser: true, justDid: true, hasTimer: true, hasMusic: true)) == nil
        case .app: !FileManager.default.fileExists(atPath: what)
        case .shortcut: false
        }
    }
    var body: some View {
        HStack(spacing: 10) {
            Text(isFirst ? "Do this" : "then").foregroundStyle(faint).frame(width: 76, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                switch step.kind {
                case .app:
                    HStack {
                        if !step.what.isEmpty { Image(nsImage: NSWorkspace.shared.icon(forFile: step.what)).resizable().frame(width: 22, height: 22); Text((step.what as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")) } else { Text("Open an app") }
                        Spacer()
                        Button(step.what.isEmpty ? "Choose…" : "Change…") { if let path = Apps.path() { step.what = path } }
                    }.frame(minHeight: 34)
                case .site: TextField("A website, like docs.google.com", text: $step.what).textFieldStyle(PlainField())
                case .order: TextField("Anything iMutter knows, like “full screen”", text: $step.what).textFieldStyle(PlainField())
                case .shortcut:
                    HStack {
                        Text("Run a Shortcut")
                        Spacer()
                        Picker("Shortcut", selection: $step.what) { Text("Choose…").tag(""); ForEach(shortcuts + (step.what.isEmpty || shortcuts.contains(step.what) ? [] : [step.what]), id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize()
                    }.frame(minHeight: 34).task { shortcuts = await Shortcuts.all() }
                }
                if isOff { Text(step.kind == .site ? "That isn’t a web address." : step.kind == .app ? "That app isn’t there any more." : "iMutter doesn’t know that one.").font(.system(size: 12.5)).foregroundStyle(warn) }
            }
            Button("Remove step", systemImage: "minus.circle", action: remove).labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

/// The black shape hearing something and answering it.
struct AssistantStage: View {
    var isOn = true
    /// For a wide strip instead of a tall page.
    var isShort = false
    private struct Turn { let said: String, title: String, got: String }
    private static let turns = [Turn(said: "What’s 18% of 42?", title: "18% of 42", got: "7.56"), Turn(said: "What was that plus 5?", title: "7.56 + 5", got: "12.56"), Turn(said: "Set a pasta timer for 8 minutes", title: "Pasta timer", got: "8 minutes"), Turn(said: "Remind me to call Mom at 5", title: "Call Mom", got: "Today at 5:00 PM"), Turn(said: "Next song", title: "", got: "Next song")]
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var at = 0
    @State private var said = ""
    @State private var talks = false
    @State private var answered = false
    var body: some View {
        let turn = Self.turns[at], big: CGFloat = isShort ? 1.12 : 1.35
        GeometryReader { g in
            ZStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isOn ? answered ? turn.got : "" : said.isEmpty ? "" : said + (answered ? "." : "")).font(brand(isShort ? 38 : 46, .bold)).tracking(-1.2).foregroundStyle(deep).lineLimit(3).minimumScaleFactor(0.5).contentTransition(.opacity)
                    if isOn, answered, !turn.title.isEmpty { Text(turn.title).font(.system(size: 15, weight: .medium)).foregroundStyle(deep.opacity(0.7)) }
                }
                .frame(width: isShort ? g.size.width * 0.5 : g.size.width - 64, height: isShort ? nil : 170, alignment: .leading)
                .position(x: isShort ? g.size.width * 0.32 : g.size.width / 2, y: isShort ? g.size.height / 2 : g.size.height * 0.7)
                EdgeCard(isOn: talks, text: said, showsEnd: true, top: isShort ? 26 : 70, widest: 170, level: { let n = CACurrentMediaTime(); return answered ? 0.05 : 0.42 + 0.3 * sin(n * 5.1) * sin(n * 2.3) })
                    .frame(width: g.size.width / big, height: g.size.height / big).scaleEffect(big).frame(width: g.size.width, height: g.size.height).allowsHitTesting(false)
            }
        }
        .accessibilityElement().accessibilityLabel(isOn ? "Asking “what’s 18% of 42” and getting 7.56" : "Saying “what’s 18% of 42”, and the words being typed")
        .task(id: isOn) { await play() }
    }
    private func play() async {
        func wait(_ s: Double) async -> Bool { (try? await Task.sleep(for: .seconds(s))) != nil }
        (at, said, talks, answered) = (0, "", false, false)
        if calm { (said, talks, answered) = (Self.turns[0].said, true, true); return }
        guard await wait(0.6) else { return }
        while true {
            for i in Self.turns.indices {
                (at, said, answered, talks) = (i, "", false, true)
                guard await wait(0.5) else { return }
                for word in Self.turns[i].said.split(separator: " ") { said += (said.isEmpty ? "" : " ") + word; guard await wait(0.2) else { return } }
                guard await wait(0.45) else { return }
                withAnimation(.smooth(duration: 0.3)) { answered = true }
                guard await wait(0.7) else { return }
                talks = false
                guard await wait(1.5) else { return }
                withAnimation(.smooth(duration: 0.25)) { answered = false }
                guard await wait(0.4) else { return }
            }
        }
    }
}
