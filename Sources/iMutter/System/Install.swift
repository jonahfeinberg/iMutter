import AppKit
import Security

/// Moves iMutter to Applications when it's opened straight from a download, so nobody has to drag it.
@MainActor
enum Mover {
    private static let skipped = "skipsMove"

    /// Returns true if iMutter is about to quit and open again from its new place.
    static func offer() -> Bool {
        let app = Bundle.main.bundleURL
        guard isDownload(app), !UserDefaults.standard.bool(forKey: skipped), let to = destination, !hasNewer(at: to) else { return false }
        let alert = question(replaces: FileManager.default.fileExists(atPath: to.path))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else {
            if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: skipped) }
            return false
        }
        quitOthers()
        if let problem = move(app, to: to) {
            let sorry = NSAlert()
            sorry.messageText = "iMutter couldn’t move itself"
            sorry.informativeText = problem + " You can drag it to Applications yourself."
            sorry.runModal()
            return false
        }
        Updates.shared.reopen(to)
        return true
    }

    static func question(replaces: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Move iMutter to Applications?"
        alert.informativeText = replaces ? "This replaces the copy that’s already there. Your settings stay." : "That’s where apps go, and it lets iMutter update itself."
        alert.addButton(withTitle: "Move it")
        alert.addButton(withTitle: "Not now")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don’t ask again"
        return alert
    }

    /// macOS runs a new download from a hidden, locked copy. Apps built or kept anywhere else are left alone.
    static func isDownload(_ app: URL) -> Bool {
        guard app.pathExtension == "app" else { return false }
        if app.path.contains("/AppTranslocation/") { return true }
        return [URL.downloadsDirectory, .desktopDirectory].contains { app.path.hasPrefix($0.path + "/") }
    }

    /// Your own Applications folder, if this account can't change the shared one.
    private static var destination: URL? {
        let shared = URL(filePath: "/Applications"), own = URL.homeDirectory.appending(path: "Applications")
        if FileManager.default.isWritableFile(atPath: shared.path) { return shared.appending(path: "iMutter.app") }
        guard (try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)) != nil else { return nil }
        return own.appending(path: "iMutter.app")
    }

    private static func info(_ app: URL) -> NSDictionary? { NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")) }
    private static func hasNewer(at app: URL) -> Bool { (info(app)?["CFBundleShortVersionString"] as? String)?.compare(Updates.version, options: .numeric) == .orderedDescending }

    private static func quitOthers() {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        others.forEach { $0.terminate() }
        let end = Date().addingTimeInterval(4)
        while others.contains(where: { !$0.isTerminated }), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }

    /// Returns what went wrong, if anything. The old copy is only thrown away once the new one is in place.
    static func move(_ app: URL, to: URL) -> String? {
        let files = FileManager.default
        if files.fileExists(atPath: to.path), info(to)?["CFBundleIdentifier"] as? String != Bundle.main.bundleIdentifier { return "There’s a different app called iMutter there." }
        guard let work = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: to, create: true) else { return "There’s no room to copy it." }
        defer { try? files.removeItem(at: work) }
        let new = work.appending(path: "iMutter.app")
        do {
            try files.copyItem(at: app, to: new)
            guard isIntact(new) else { return "The copy was damaged." }
            // macOS already checked this app when it was opened. Without this it would keep running from the hidden copy.
            unmark(new)
            if files.fileExists(atPath: to.path) { try Trash.discard(to) }
            try files.moveItem(at: new, to: to)
        } catch { return "macOS didn’t allow it." }
        if let old = original(app), old.standardizedFileURL != to.standardizedFileURL { try? Trash.discard(old) }
        return nil
    }

    private static func isIntact(_ app: URL) -> Bool {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess && SecStaticCodeCheckValidity(code!, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess
    }

    private static func unmark(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in [app] + inside { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// The download itself, when this is running from the hidden copy. The function isn't in Apple's headers, so it might not be there.
    private static func original(_ app: URL) -> URL? {
        guard app.path.contains("/AppTranslocation/") else { return app }
        typealias Find = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY), let found = dlsym(security, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        guard let url = unsafeBitCast(found, to: Find.self)(app as CFURL, nil)?.takeRetainedValue() as URL?, !url.path.contains("/AppTranslocation/") else { return nil }
        return url
    }
}

enum Trash {
    /// Copies made for testing use a folder of their own instead of the real Trash.
    static func discard(_ url: URL) throws {
        if let fake = Paths.pretend("IMUTTER_TRASH") { try FileManager.default.moveItem(at: url, to: URL(filePath: fake).appending(path: UUID().uuidString + "-" + url.lastPathComponent)) } else { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    }
}

/// Takes iMutter off this Mac.
@MainActor
enum Uninstall {
    static func question() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Uninstall iMutter?"
        alert.informativeText = "This deletes the models\(size.map { " (\($0))" } ?? "") and moves the app to the Trash."
        alert.addButton(withTitle: "Uninstall").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.buttons[0].keyEquivalent = ""
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Also remove my settings, history and plugins"
        alert.suppressionButton?.state = .on
        return alert
    }

    static func ask() {
        let alert = question()
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let everything = alert.suppressionButton?.state == .on
        Task {
            let problems = await remove(everything: everything)
            if !problems.isEmpty {
                let sorry = NSAlert()
                sorry.messageText = "Almost done"
                sorry.informativeText = "macOS didn’t let iMutter remove these, so drag them to the Trash:\n\n" + problems.map(\.path).joined(separator: "\n")
                sorry.addButton(withTitle: "Show me")
                sorry.runModal()
                NSWorkspace.shared.activateFileViewerSelecting(problems)
            }
            NSApp.terminate(nil)
        }
    }

    /// Returns what couldn't be removed. Models are deleted, since they can be downloaded again. Anything of yours goes to the Trash.
    static func remove(everything: Bool) async -> [URL] {
        guard let id = Bundle.main.bundleIdentifier, !id.hasSuffix(".test") || Paths.pretend("IMUTTER_HOME") != nil else { return [] }
        let files = FileManager.default
        var stuck: [URL] = []
        if Dictation.shared.isActive { Dictation.shared.cancel(quietly: true) }
        HotkeyCenter.shared.end()
        Downloads.shared.cancelSpeech()
        Downloads.shared.cancelLanguage()
        await LanguageModel.shared.unload()
        if LoginItem.isOn { LoginItem.set(false) }
        if files.fileExists(atPath: Paths.models.path) { do { try files.removeItem(at: Paths.models) } catch { stuck.append(Paths.models) } }
        if everything {
            do { try Trash.discard(Paths.root) } catch { stuck.append(Paths.root) }
            UserDefaults.standard.removePersistentDomain(forName: id)
            for folder in ["Caches", "HTTPStorages"] { try? files.removeItem(at: URL.libraryDirectory.appending(path: folder).appending(path: id)) }
        } else {
            // If iMutter ever comes back, the setup guide has to get the models again.
            Settings.shared.choices.didSetup = false
        }
        // Takes iMutter out of the Microphone and Accessibility lists. It only works while the app is still here.
        await Task.detached {
            let reset = Process()
            reset.executableURL = URL(filePath: "/usr/bin/tccutil")
            reset.arguments = ["reset", "All", id]
            reset.standardOutput = FileHandle.nullDevice
            reset.standardError = FileHandle.nullDevice
            if (try? reset.run()) != nil { reset.waitUntilExit() }
        }.value
        do { try Trash.discard(Bundle.main.bundleURL) } catch { stuck.append(Bundle.main.bundleURL) }
        return stuck
    }

    private static var size: String? {
        let all = FileManager.default.enumerator(at: Paths.models, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])?.compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize } }.reduce(0, +) ?? 0
        return all > 1_000_000 ? ByteCountFormatter.string(fromByteCount: Int64(all), countStyle: .file) : nil
    }
}
