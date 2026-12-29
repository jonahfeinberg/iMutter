import AppKit
import CryptoKit
import Security

/// Looks on GitHub for a newer version, when iMutter opens, once a day or when asked, and puts it in this one's place.
@MainActor @Observable
final class Updates {
    struct Release {
        let version: String, page: URL
        var file: URL?
        /// SHA-256 of the file, from GitHub.
        var sum = ""
    }
    private struct Trouble: Error { let text: String }

    static let shared = Updates()
    private(set) var message = ""
    private(set) var found: Release?
    private(set) var isBusy = false
    /// Updating didn't work, so the page on GitHub is the way.
    private(set) var failed = false
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1" }
    private static func isNewer(_ v: String) -> Bool { v.compare(version, options: .numeric) == .orderedDescending }

    /// `quietly` is for setup: when there's nothing new, or no internet, nobody has to know.
    func check(quietly: Bool = false) {
        Task { await look(at: feed.0, host: feed.1); if quietly, found == nil { message = "" } }
    }

    private var feed: (URL, String) {
        // Copies made for testing can look at a pretend release instead.
        if let fake = Paths.pretend("IMUTTER_FEED").flatMap(URL.init) { return (fake, "127.0.0.1") }
        return (URL(string: "https://api.github.com/repos/jonahfeinberg/iMutter/releases/latest")!, "github.com")
    }

    /// When iMutter opens. Says something only if there's a new version.
    func checkAtLaunch() {
        let c = Settings.shared.choices
        guard c.checksDaily, c.didSetup else { return }
        Task {
            // The internet may need a moment after the Mac starts.
            for wait in [2.0, 20, 60] {
                try? await Task.sleep(for: .seconds(wait))
                if found != nil { return }
                if await look(at: feed.0, host: feed.1) { break }
                message = ""
            }
            guard let found else { message = ""; return }
            await tell(found)
        }
    }

    /// From the menu bar. This one always answers.
    func checkNow() {
        Task {
            Dictation.shared.say("Checking for updates…", lasts: 12)
            await settle()
            await look(at: feed.0, host: feed.1)
            if let found { await tell(found) } else { Dictation.shared.say(message) }
        }
    }

    private func tell(_ new: Release) async {
        while Dictation.shared.isActive || SetupWindow.shared.isOpen { try? await Task.sleep(for: .seconds(1)) }
        UserDefaults.standard.set(new.version, forKey: Self.told)
        Dictation.shared.say("iMutter \(new.version) is out!", button: "Update", lasts: 15) { self.open() }
    }

    // MARK: Every day at noon

    private static let checked = "lastUpdateCheck", told = "toldAboutVersion"
    @ObservationIgnored private var retry = Date.distantPast

    /// The latest noon that has passed.
    nonisolated static func noon(before now: Date, _ calendar: Calendar = .current) -> Date {
        let today = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? now
    }

    /// Called every few seconds. If the Mac was asleep at noon, this happens when it wakes up.
    func checkDaily(now: Date = Date()) {
        let c = Settings.shared.choices, saved = UserDefaults.standard
        guard c.checksDaily, c.didSetup, !isBusy, now >= retry, !Dictation.shared.isActive, Dictation.shared.notice == nil else { return }
        // Starts with the next noon.
        guard let last = saved.object(forKey: Self.checked) as? Date else { saved.set(now, forKey: Self.checked); return }
        guard last < Self.noon(before: now) || last > now.addingTimeInterval(86400) else { return }
        retry = now.addingTimeInterval(1800)
        Task {
            // Without internet, it tries again in half an hour.
            guard await look(at: feed.0, host: feed.1) else { message = ""; return }
            saved.set(now, forKey: Self.checked)
            guard let found else { message = ""; return }
            // Once for each version. After that, it's in the menu.
            guard saved.string(forKey: Self.told) != found.version else { return }
            while Dictation.shared.isActive || Dictation.shared.notice != nil { try? await Task.sleep(for: .seconds(1)) }
            await tell(found)
        }
    }

    /// Updates, with the page that shows how it's going.
    func open() { SettingsWindow.shared.show(.about); install() }

    /// Gives a check that's still running a moment to finish.
    func settle() async { for _ in 0..<20 where isBusy { try? await Task.sleep(for: .milliseconds(100)) } }

    func openPage() { if let found { NSWorkspace.shared.open(found.page) } }

    /// False if GitHub didn't answer.
    @discardableResult
    func look(at feed: URL, host: String) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        message = "Checking…"
        found = nil
        failed = false
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String, browser_download_url: URL, digest: String? }
            let tag_name: String, html_url: URL, assets: [Asset]?
        }
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { message = "Couldn’t reach GitHub. Check your internet."; return false }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let answer = try? JSONDecoder().decode(Answer.self, from: data) else { message = "No updates have been published yet."; return false }
        let new = answer.tag_name.trimmingCharacters(in: .init(charactersIn: "v"))
        guard Self.isNewer(new), answer.html_url.host() == host else { message = "You have the newest version."; return true }
        var release = Release(version: new, page: answer.html_url)
        if let asset = answer.assets?.first(where: { $0.name == "iMutter.zip" }), asset.browser_download_url.host() == host, let sum = asset.digest, sum.hasPrefix("sha256:") { release.file = asset.browser_download_url; release.sum = String(sum.dropFirst(7)) }
        found = release
        message = "Version \(new) is ready."
        return true
    }

    func install() {
        guard !Dictation.shared.isActive else { message = "Finish talking first, then try again."; return }
        Task {
            guard await replace() else { return }
            // Someone may have started talking during the download.
            while Dictation.shared.isActive { try? await Task.sleep(for: .milliseconds(300)) }
            reopen()
        }
    }

    /// Downloads the new version, checks it, and swaps it in. This one keeps running until it's reopened.
    func replace() async -> Bool {
        guard let found, !isBusy else { return false }
        isBusy = true
        failed = false
        defer { isBusy = false }
        let app = Bundle.main.bundleURL
        var work: URL?
        defer { if let work { try? FileManager.default.removeItem(at: work) } }
        do {
            guard let file = found.file else { throw Trouble(text: "This one has to be downloaded from GitHub.") }
            // macOS runs an app from a hidden, locked copy until it has been moved somewhere.
            guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/") else { throw Trouble(text: "Move iMutter to Applications and open it from there first.") }
            guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw Trouble(text: "iMutter can’t change things in the folder it’s in.") }
            message = "Downloading \(found.version)…"
            guard let (temporary, response) = try? await URLSession.shared.download(from: file), (response as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble(text: "The download didn’t finish. Check your internet.") }
            message = "Installing…"
            // On the same disk as the app, so the swap is a single move.
            guard let folder = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw Trouble(text: "There’s nowhere to unpack the update.") }
            work = folder
            let zip = folder.appending(path: "iMutter.zip"), out = folder.appending(path: "new"), new = out.appending(path: "iMutter.app")
            try FileManager.default.moveItem(at: temporary, to: zip)
            let id = Bundle.main.bundleIdentifier ?? "", old = app, version = found.version, sum = found.sum
            let problem = await Task.detached { () -> String? in
                guard let data = try? Data(contentsOf: zip, options: .mappedIfSafe), SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sum else { return "The download was damaged. Nothing changed." }
                let unpack = Process()
                unpack.executableURL = URL(filePath: "/usr/bin/ditto")
                unpack.arguments = ["-x", "-k", zip.path, out.path]
                guard (try? unpack.run()) != nil else { return "The update couldn’t be unpacked. Nothing changed." }
                unpack.waitUntilExit()
                guard unpack.terminationStatus == 0 else { return "The update couldn’t be unpacked. Nothing changed." }
                let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
                guard info?["CFBundleIdentifier"] as? String == id, info?["CFBundleShortVersionString"] as? String == version, Self.isTrusted(new, after: old) else { return "The update doesn’t look right. Nothing changed." }
                return nil
            }.value
            if let problem { throw Trouble(text: problem) }
            _ = try FileManager.default.replaceItemAt(app, withItemAt: new)
            message = "Updated. Reopening…"
            return true
        } catch {
            message = (error as? Trouble)?.text ?? "macOS didn’t let iMutter replace itself."
            failed = true
            return false
        }
    }

    /// Nothing inside was changed after signing. Once iMutter is signed with a Developer ID, only the same developer's version will do.
    nonisolated private static func isTrusted(_ new: URL, after old: URL) -> Bool {
        func code(_ url: URL) -> SecStaticCode? { var c: SecStaticCode?; return SecStaticCodeCreateWithPath(url as CFURL, [], &c) == errSecSuccess ? c : nil }
        func team(_ c: SecStaticCode) -> String? {
            var rule: SecRequirement?, info: CFDictionary?
            guard SecRequirementCreateWithString("anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13]" as CFString, [], &rule) == errSecSuccess, SecStaticCodeCheckValidity(c, [], rule) == errSecSuccess,
                  SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
            return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
        }
        guard let next = code(new), SecStaticCodeCheckValidity(next, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess else { return false }
        guard let now = code(old), let mine = team(now) else { return true }
        return team(next) == mine
    }

    /// Opens the new version, or iMutter in its new place, as soon as this one has quit.
    func reopen(_ app: URL = Bundle.main.bundleURL, quit: Bool = true) {
        let wait = Process()
        wait.executableURL = URL(filePath: "/bin/sh")
        wait.arguments = ["-c", #"while kill -0 "$0" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open "$1""#, "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        do { try wait.run() } catch { message = "Updated. Quit iMutter and open it again."; return }
        if quit { NSApp.terminate(nil) }
    }
}
