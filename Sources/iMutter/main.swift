import AppKit

JavaScript.runIfAsked()
signal(SIGPIPE, SIG_IGN)  // A plugin or model that quits early mustn't take the app with it.
let checksScreen = !Set(CommandLine.arguments).isDisjoint(with: ["look", "edge", "windows", "act", "preview", "noon", "card", "tabs", "sizes", "returns", "news", "linked", "menus", "menu", "play", "hover", "sides", "type", "scenes", "setup", "stop", "launch", "watching", "icon", "hovers"])
if CommandLine.arguments.contains("--check"), !checksScreen {
    Task { await Checks.run(CommandLine.arguments); exit(0) }
    dispatchMain()
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
if checksScreen { MainActor.assumeIsolated { Windows.shared.pretendsFront = true }; Task { await Checks.run(CommandLine.arguments); exit(0) } } else { app.delegate = delegate }
app.setActivationPolicy(.accessory)
app.run()
