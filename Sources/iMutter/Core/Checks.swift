import AppKit
import AVFoundation
import Foundation

/// Tests run from the command line: `iMutter --check text cases.tsv` and `iMutter --check audio file.wav …`.
enum Checks {
    static func run(_ arguments: [String]) async {
        let rest = Array(arguments.drop { $0 != "--check" }.dropFirst())
        do {
            switch rest.first {
            case "text": try await text(rest[1])
            case "audio": for file in rest.dropFirst() { try await audio(file) }
            case "flow": for file in rest.dropFirst() { try await flow(file) }
            case "extras": try await extras(Array(rest.dropFirst()))
            case "windows": await windows(rest[1])
            case "type": await type()
            default: print("Say what to check: text, audio, flow, windows or type.")
            }
        } catch { print("Failed:", error.localizedDescription) }
        await LanguageModel.shared.unload()
    }

    private static func text(_ path: String) async throws {
        var start = Date()
        try await LanguageModel.shared.load()
        var rules = CleanRules()
        rules.code = true
        _ = try await Cleaner.clean("Hello there.", rules)
        print(String(format: "ready in %.1f s", Date().timeIntervalSince(start)))
        var right = 0, total = 0, times: [Double] = []
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.components(separatedBy: "\t").map { $0.replacingOccurrences(of: "\\n", with: "\n") }
            guard parts.count == 2 else { continue }
            start = Date()
            let used = Cleaner.needsModel(parts[0], rules)
            let got = used ? try await Cleaner.clean(parts[0], rules) : parts[0]
            if used { times.append(Date().timeIntervalSince(start)) }
            let same = parts[1].components(separatedBy: "|").contains { squash($0) == squash(got) }
            total += 1
            right += same ? 1 : 0
            if !same { print("DIFF\n  said \(parts[0])\n  want \(parts[1])\n  got  \(got)") }
        }
        times.sort()
        print("\(right)/\(total) right;", times.isEmpty ? "" : String(format: "model used %d times, typical %.2f s, slowest %.2f s", times.count, times[times.count / 2], times.last!))
    }

    /// Everything between the microphone and the keyboard: what would be typed, moment by moment.
    @MainActor
    private static func flow(_ path: String) async throws {
        let all = try samples(path), choices = Choices(), rules = CleanRules()
        try await SpeechEngine.shared.load()
        try await LanguageModel.shared.load()
        _ = try await Cleaner.clean("Hello there.", rules)
        let listener = LiveListener(), composer = Composer(rules: rules), start = Date()
        var at = 0, steady = Steady(), last = "", rewrites = 0
        func show() {
            let text = Rules.finish(composer.text, choices: choices, place: Place(), isFinal: false).text
            guard text != last else { return }
            if !text.hasPrefix(last) { rewrites += 1 }
            last = text
            print(String(format: "%5.2f", Date().timeIntervalSince(start)), text.replacingOccurrences(of: "\n", with: " / "))
        }
        composer.onChange = { show() }
        print("== \(URL(filePath: path).lastPathComponent) \(String(format: "%.1f s", Double(all.count) / 16000))")
        while at < all.count {
            let now = min(all.count, Int(Date().timeIntervalSince(start) * 16000))
            await listener.add(Array(all[at..<now]))
            at = now
            if let heard = try await listener.read() { composer.hear(steady.take(heard), quiet: heard.quiet); show() }
            try await Task.sleep(for: .milliseconds(90))
        }
        let began = Date(), heard = try await listener.finish()
        let text = Rules.finish(await composer.finish(heard.text, finalCheck: true), choices: choices, place: Place()).text
        print("FINAL", text, String(format: "(%.2f s after letting go, %d live rewrites)", Date().timeIntervalSince(began), rewrites))
    }

    /// Files, plugins, voice matching, snippets and styles. Give it a recording of one voice, then of another.
    @MainActor
    private static func extras(_ files: [String]) async throws {
        var text = ""
        try await SoundFile.transcribe(URL(filePath: files[0])) { t, _ in text = t }
        print("file:", text)
        let me = try samples(files[0]), other = try samples(files[1]), had = await Voice.shared.isTaught
        if had { print("voice: skipped, one is already saved") } else {
            let learned = await Voice.shared.learn(me)
            print("voice: learned \(learned), me \(await Voice.shared.isMe(Array(me.prefix(48000)))), other \(await Voice.shared.isMe(Array(other.prefix(48000))))")
            await Voice.shared.forget()
        }
        print("plugins:", Plugin.all().map(\.id), await Plugin.apply("hello there", on: Plugin.all().map(\.id)))
        var c = Choices(), place = Place(bundle: "com.apple.MobileSMS", before: "ok so")
        c.words.append(KnownWord(word: "Aziz", heardAs: ["a Cs"]))
        for s in ["Yes, I'm coming with Maya.", "Shrug.", "Tell a Cs I'm running late"] { print("friends:", Rules.finish(s, choices: c, place: place).text) }
        for e in [WritingStyle.relaxed, "Hey Maya, Im running late so dont wait for me. can u meet at 7:30 p.m. instead? i think Sams coming 2", "HEY MAYA"] {
            let w = WritingStyle(name: "x", example: e)
            print("style:", w.apply("I’m here! Will you call Priya at 8 PM? Maya said it’s fine, you know.", keeping: [], isFinal: true), w.swaps)
        }
        place = Place(bundle: "com.apple.Notes", before: "First line.\n")
        let r = Rules.finish("This is **big**. New line paste my clipboard here.", choices: c, place: place, clipboard: "COPIED")
        print("notes:", r)
        print("fixes:", Dictation.fixes(from: "I saw Zeez at lunch", to: "I saw Aziz at lunch"))
    }

    /// Saves a picture of every settings page and setup step.
    @MainActor
    private static func windows(_ folder: String) async {
        func shoot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(450))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) else { print("no window for", name); return }
            let process = Process()
            process.executableURL = URL(filePath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", folder + "/" + name + ".png"]
            try? process.run()
            process.waitUntilExit()
        }
        for page in SettingsWindow.Page.allCases { SettingsWindow.shared.show(page); await shoot("settings-" + page.rawValue.replacingOccurrences(of: " ", with: "-")) }
        print("in the Dock while open:", NSApp.activationPolicy() == .regular)
        SettingsWindow.shared.close()
        try? await Task.sleep(for: .milliseconds(600))
        print("in the Dock after closing:", NSApp.activationPolicy() == .regular)
        for step in SetupWindow.Step.allCases { SetupWindow.shared.show(step: step); try? await Task.sleep(for: .seconds(1.4)); await shoot("setup-" + String(format: "%02d", step.rawValue)); SetupWindow.shared.close(); try? await Task.sleep(for: .milliseconds(60)) }
    }

    /// Types into the test window (tests/TypeBox.swift), which must be in front.
    @MainActor
    private static func type() async {
        guard AX.isAllowed else { return print("Needs Accessibility.") }
        guard NSWorkspace.shared.frontmostApplication?.localizedName == "TypeBox", let field = TypingField() else { return print("TypeBox isn’t in front.") }
        var right = 0
        let steps = ["Let’s meet", "Let’s meet on Tuesday at noon, if that works for everyone", "Let’s meet on Thursday at noon, if that works for everyone", "Let’s meet on Thursday at noon. 🫠 x² ¯\\_(ツ)_/¯", "Things:\n- Eggs\n- Oat milk\n", "", "Done."]
        for (i, step) in steps.enumerated() {
            let start = Date(), ok = await field.write(step), spent = Date().timeIntervalSince(start)
            try? await Task.sleep(for: .milliseconds(150))
            let got = AX.element(AX.app(field.pid), kAXFocusedUIElementAttribute).flatMap { AX.text($0, kAXValueAttribute) } ?? "?"
            let want = (field.place.before ?? "") + step
            if ok, got == want { right += 1 } else { print("DIFF step \(i) ok=\(ok)\n  want \(want.debugDescription)\n  got  \(got.debugDescription)") }
            print(String(format: "step %d took %.0f ms", i, spent * 1000), field.bounds(of: .init(location: 0, length: 4)).map { "at \($0)" } ?? "no position")
        }
        print("\(right)/\(steps.count) typed right")
    }

    static func squash(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace && !",.!?;:\"“”".contains($0) } }

    static func samples(_ path: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: URL(filePath: path))
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: input)
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * 16000 / file.processingFormat.sampleRate) + 64)!
        var used = false
        AVAudioConverter(from: file.processingFormat, to: format)!.convert(to: output, error: nil) { _, status in
            status.pointee = used ? .endOfStream : .haveData
            used = true
            return input
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    /// Plays a recording into the listener at real speed.
    private static func audio(_ path: String) async throws {
        let all = try samples(path)
        try await SpeechEngine.shared.load()
        let listener = LiveListener()
        var at = 0, reads: [Double] = [], last = ""
        let start = Date()
        print("== \(URL(filePath: path).lastPathComponent) \(String(format: "%.1f s", Double(all.count) / 16000))")
        while at < all.count {
            let now = min(all.count, Int(Date().timeIntervalSince(start) * 16000))
            await listener.add(Array(all[at..<now]))
            at = now
            let began = Date()
            if let heard = try await listener.read(), heard.text != last {
                last = heard.text
                print(String(format: "%5.2f", Date().timeIntervalSince(start)), last)
            }
            reads.append(Date().timeIntervalSince(began))
            try await Task.sleep(for: .milliseconds(120))
        }
        let began = Date(), final = try await listener.finish()
        reads.sort()
        print("FINAL", final.text)
        print(String(format: "read typical %.0f ms, slowest %.0f ms, last pass %.0f ms", reads[reads.count / 2] * 1000, reads.last! * 1000, Date().timeIntervalSince(began) * 1000))
    }
}
