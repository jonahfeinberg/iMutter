import AppKit
import AVFoundation
import CoreAudio

// State is confined to `queue` or guarded by `lock`.
/// Collects 16 kHz mono sound from the chosen microphone.
final class Microphone: @unchecked Sendable {
    private struct NoInput: LocalizedError { var errorDescription: String? { "No microphone found." } }
    private let queue = DispatchQueue(label: "microphone")  // Starting audio hardware can block, so never on main.
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var observer: Any?
    private var fresh: [Float] = []
    private var smoothed: Float = 0
    private var device = ""

    /// Current loudness, 0 to 1.
    var level: Float { lock.withLock { smoothed } }
    /// Sound since the last call.
    func take() -> [Float] {
        if let feed = Self.feed { let new = feed(); return feedIsOn ? new : [] }
        return lock.withLock { defer { fresh = [] }; return fresh }
    }
    /// For checks: sound from a file instead.
    nonisolated(unsafe) static var feed: (() -> [Float])?
    private var feedIsOn = false

    func start(device: String) async throws {
        if let feed = Self.feed { _ = feed(); feedIsOn = true; return }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                self.tearDown()
                self.device = device
                self.lock.withLock { self.fresh = []; self.smoothed = 0 }
                done.resume(with: Result { try self.run() })
            }
        }
    }

    func stop() { feedIsOn = false; queue.async { self.tearDown(); self.lock.withLock { self.smoothed = 0 } } }

    private func tearDown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func run() throws {
        let engine = AVAudioEngine()
        if !device.isEmpty, var id = AudioDevices.inputs().first(where: { $0.uid == device })?.id, let unit = engine.inputNode.audioUnit {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let input = engine.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, input.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { throw NoInput() }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: input) { [weak self] chunk, _ in
            let capacity = AVAudioFrameCount(Double(chunk.frameLength) * 16000 / input.sampleRate) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var used = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = used ? .noDataNow : .haveData
                used = true
                return chunk
            }
            guard let data = converted.floatChannelData?[0], converted.frameLength > 0 else { return }
            self?.append(UnsafeBufferPointer(start: data, count: Int(converted.frameLength)))
        }
        self.engine = engine
        // Plugging in headphones stops the engine. Carry on with the new device.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async {
                guard let self, self.engine === engine else { return }
                self.tearDown()
                try? self.run()
            }
        }
        engine.prepare()
        do { try engine.start() } catch { tearDown(); throw error }
    }

    private func append(_ chunk: UnsafeBufferPointer<Float>) {
        let rms = (chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()
        // Map roughly -50...-15 dB to 0...1, rising fast and falling slowly.
        let target = max(0, min(1, (20 * log10(max(rms, 1e-6)) + 50) / 35))
        lock.withLock {
            fresh.append(contentsOf: chunk)
            smoothed += (target - smoothed) * (target > smoothed ? 0.6 : 0.15)
        }
    }
}

enum AudioDevices {
    struct Input: Identifiable, Hashable { let id: AudioDeviceID, uid: String, name: String }

    static func get<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ start: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain), out = start, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &out) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) } == noErr ? out : nil
    }

    static func set<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain), value = value, can = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(object, &address, &can) == noErr, can.boolValue else { return false }
        return withUnsafePointer(to: &value) { AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
    }

    static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr ? ids : []
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String { (get(object, selector, start(nil)) ?? nil).map { $0.takeRetainedValue() as String } ?? "" }
    private static func start(_ v: Unmanaged<CFString>?) -> Unmanaged<CFString>? { v }
    private static func get(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ v: Unmanaged<CFString>?) -> Unmanaged<CFString>?? { get(object, selector, kAudioObjectPropertyScopeGlobal, v) }

    /// Runs when something is plugged in or out.
    static func onChange(_ run: @escaping @MainActor () -> Void) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in MainActor.assumeIsolated { run() } }
    }

    static func inputs() -> [Input] {
        list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).compactMap { id in
            guard !list(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput).isEmpty else { return nil }
            let name = string(id, kAudioObjectPropertyName)
            return name.isEmpty || name.hasPrefix("CADefaultDevice") ? nil : Input(id: id, uid: string(id, kAudioDevicePropertyDeviceUID), name: name)
        }
    }

    /// Headphones or earbuds, wired or not.
    static var wearingHeadphones: Bool {
        guard let out = get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)) else { return false }
        let transport = get(out, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) ?? 0
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE { return true }
        return get(out, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput, UInt32(0)) == 0x6864_706E  // 'hdpn'
    }
}

/// Pauses music and video while the person talks, then carries on.
@MainActor
enum Music {
    private static let players: Set<String> = ["com.apple.Music", "com.spotify.client", "com.apple.TV", "com.apple.podcasts", "org.videolan.vlc", "com.colliderli.iina", "com.apple.QuickTimePlayerX", "com.google.Chrome", "com.apple.Safari", "com.apple.WebKit.GPU", "org.mozilla.firefox", "company.thebrowser.Browser", "com.brave.Browser", "com.microsoft.edgemac"]
    private static var isPaused = false

    /// Someone else is using the microphone.
    static var isInCall: Bool {
        AudioDevices.list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).contains { AudioDevices.get($0, kAudioProcessPropertyIsRunningInput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1 && !AudioDevices.string($0, kAudioProcessPropertyBundleID).contains("imutter") }
    }

    /// `inCalls` counts sound during a call too, for when the person asks for it out loud.
    private static func isPlaying(inCalls: Bool = false) -> Bool {
        let all = AudioDevices.list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).map { id in
            (bundle: AudioDevices.string(id, kAudioProcessPropertyBundleID),
             out: AudioDevices.get(id, kAudioProcessPropertyIsRunningOutput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1,
             mic: AudioDevices.get(id, kAudioProcessPropertyIsRunningInput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1)
        }
        if let p = all.first(where: { p in p.out && players.contains { p.bundle == $0 || p.bundle.hasPrefix($0 + ".helper") } }) { lastPlayer = p.bundle }
        // Someone else using the microphone means a call. Leave that alone.
        if !inCalls, all.contains(where: { $0.mic && !$0.bundle.contains("imutter") }) { return false }
        return all.contains { p in p.out && players.contains { p.bundle == $0 || p.bundle.hasPrefix($0 + ".helper") } }
    }

    /// The last app that made sound, so "play" goes back to it.
    private static var lastPlayer: String?
    private static var watched: AudioDeviceID?

    /// Looks at who's playing whenever sound starts, and never in between.
    static func begin() {
        func listen(_ id: AudioObjectID, _ what: AudioObjectPropertySelector, _ run: @escaping @MainActor () -> Void) {
            var address = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(id, &address, .main) { _, _ in MainActor.assumeIsolated { run() } }
        }
        func watch() {
            _ = isPlaying()
            guard let output, output != watched else { return }
            watched = output
            listen(output, kAudioDevicePropertyDeviceIsRunningSomewhere) { _ = isPlaying() }
        }
        listen(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, watch)
        watch()
    }

    /// Music apps with their own Play in the menus. The keyboard's play key opens Apple Music when nothing has played yet, even with Spotify open.
    private static let apps = ["com.spotify.client", "com.apple.Music"]

    /// Presses it in the music app that's open. False if the key is the better way.
    private static func press(_ titles: [String], looks: Bool = false) -> Bool {
        let open = NSWorkspace.shared.runningApplications.filter { apps.contains($0.bundleIdentifier ?? "") }
        // A video that was playing before goes on with the key.
        if let lastPlayer, !apps.contains(where: lastPlayer.hasPrefix) { return false }
        let front = NSWorkspace.shared.frontmostApplication, order = [lastPlayer, front?.bundleIdentifier] + apps
        guard let app = order.compactMap({ id in id.flatMap { id in open.first { id.hasPrefix($0.bundleIdentifier ?? "-") } } }).first else { return false }
        return Actions.choose(titles, in: AX.app(app.processIdentifier), looks: looks)
    }

    /// Spotify looks like it's playing for a few seconds after it stops, but its menu always knows. False if it was already quiet.
    private static func stop() -> Bool {
        if press(["Pause"]) { return true }
        if press(["Play"], looks: true) { return false }
        playPause()
        return true
    }

    /// For checks: pauses with headphones or a call too.
    static var always = false
    private static var pausedAt = Date.distantPast, resuming: Task<Void, Never>?

    static func pause() {
        resuming?.cancel()
        guard !isPaused, always || !AudioDevices.wearingHeadphones, isPlaying(inCalls: always), stop() else { return }
        (isPaused, pausedAt) = (true, Date())
    }

    static func resume() {
        guard isPaused else { return }
        resuming?.cancel()
        resuming = Task {
            // After a quick tap, the music app's menu doesn't know it's paused yet.
            try? await Task.sleep(for: .seconds(max(0, 1 + pausedAt.timeIntervalSinceNow)))
            guard !Task.isCancelled, isPaused else { return }
            isPaused = false
            if !press(["Play"]), !isPlaying() { playPause() }
        }
    }

    /// For checks: every app with sound going out or in.
    static var sounds: [String] {
        AudioDevices.list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).compactMap { id in
            let out = AudioDevices.get(id, kAudioProcessPropertyIsRunningOutput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1, mic = AudioDevices.get(id, kAudioProcessPropertyIsRunningInput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1
            return out || mic ? AudioDevices.string(id, kAudioProcessPropertyBundleID) + (out ? " out" : "") + (mic ? " mic" : "") : nil
        }
    }
    static var playsNow: Bool { isPlaying(inCalls: true) }
    /// Something is playing, was paused for listening, or was changed by voice a little while ago.
    static var isAround: Bool { isPaused || isPlaying(inCalls: true) || (touched.map { Date().timeIntervalSince($0) < 1800 } ?? false) }
    private static var touched: Date?
    /// What played last was a music app, and not a browser or a video.
    static var isInApp: Bool { isAround && lastPlayer.map { p in apps.contains { p.hasPrefix($0) } } ?? false }
    /// Probably a video: what played last was a browser or a video player.
    static var isVideo: Bool { lastPlayer.map { p in !apps.contains { p.hasPrefix($0) } && !p.hasPrefix("com.apple.podcasts") } ?? false }
    /// A new video starts by itself, so there's nothing to start again after listening.
    static func moved() { isPaused = false; touched = Date() }

    /// What the person asked for.
    static func order(_ m: Order.Media) async -> Actions.Result {
        switch m {
        case .pause:
            // It's already quiet, because someone is talking. Now it stays that way.
            if isPaused { isPaused = false } else if !isPlaying(inCalls: true) || !stop() { return .failed("Nothing is playing.") }
        case .play:
            // Starts again by itself when the keys are let go.
            if !isPaused {
                let isOn = isPlaying(inCalls: true)
                if !press(["Play"]), !isOn { playPause() }
            }
        case .nextVideo, .nextEpisode: return await order(.next)
        case .lastVideo, .lastEpisode: return await order(.last)
        case .next, .last:
            if isPaused || isPlaying(inCalls: true) || !press(m == .next ? ["Next"] : ["Previous"]) { key(m == .next ? 17 : 18) }
            if isPaused {
                // The new song may start on its own.
                try? await Task.sleep(for: .milliseconds(900))
                if isPlaying() { isPaused = false }
            }
        case .louder, .quieter:
            guard let now = volume else { key(m == .louder ? 0 : 1); break }
            let new = min(max(now + (m == .louder ? 0.12 : -0.12), 0), 1)
            _ = setVolume(new)
            return .done("Volume \(Int((new * 100).rounded()))%")
        case .mute, .unmute:
            guard setMuted(m == .mute) else { key(7); break }
        }
        touched = Date()
        return .done(m.rawValue)
    }

    // MARK: Volume

    private static var output: AudioDeviceID? { AudioDevices.get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)) }
    static var outputName: String? { output.map { AudioDevices.string($0, kAudioDevicePropertyDeviceUID) }.flatMap { $0.isEmpty ? nil : $0 } }
    static var outputs: [AudioDeviceID] { AudioDevices.list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices) }
    static var volume: Double? { output.flatMap { AudioDevices.get($0, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, Float32(0)) }.map(Double.init) }
    static func setVolume(_ v: Double) -> Bool {
        guard let output else { return false }
        if v > 0 { _ = setMuted(false) }
        return AudioDevices.set(output, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, Float32(v))
    }
    static var isMuted: Bool { output.flatMap { AudioDevices.get($0, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, UInt32(0)) } == 1 }
    static func setMuted(_ on: Bool) -> Bool { output.map { AudioDevices.set($0, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, UInt32(on ? 1 : 0)) } ?? false }

    private static func playPause() { key(16) }

    /// The music keys on the keyboard.
    private static func key(_ code: Int) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (code << 16) | (state << 8), data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
