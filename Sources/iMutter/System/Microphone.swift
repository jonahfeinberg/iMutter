import AppKit
import AVFoundation
import CoreAudio

/// One microphone, opened straight from the hardware. AVAudioEngine needs 0.3 seconds before the first sound comes in, and this needs less than 0.1.
private final class Source {
    let device: AudioDeviceID, rate: Double
    private var proc: AudioDeviceIOProcID?

    /// `heard` gets 16 kHz mono sound, and when it was said, on `queue`. Nil if this microphone needs the slower way.
    init?(_ device: AudioDeviceID, on queue: DispatchQueue, heard: @escaping ([Float], Double) -> Void) {
        guard let format = AudioDevices.get(device, kAudioDevicePropertyStreamFormat, kAudioObjectPropertyScopeInput, AudioStreamBasicDescription()),
              format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32, format.mSampleRate > 0,
              let input = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.mSampleRate, channels: 1, interleaved: false),
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        self.device = device
        rate = format.mSampleRate
        let made = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, data, time, _, _ in
            guard let part = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: data)).first, let samples = part.mData?.assumingMemoryBound(to: Float.self), part.mNumberChannels > 0 else { return }
            let channels = Int(part.mNumberChannels), count = Int(part.mDataByteSize) / 4 / channels
            guard count > 0, let chunk = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(count)), let mono = chunk.floatChannelData?[0],
                  let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(Double(count) * 16000 / input.sampleRate) + 32) else { return }
            chunk.frameLength = AVAudioFrameCount(count)
            // Big sound boxes have many inputs, mostly empty, and the microphone goes in the first.
            let mixed = channels > 2 ? 1 : channels
            for i in 0..<count { var sum: Float = 0; for c in 0..<mixed { sum += samples[i * channels + c] }; mono[i] = sum / Float(mixed) }
            var used = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = used ? .noDataNow : .haveData
                used = true
                return chunk
            }
            guard let out = converted.floatChannelData?[0], converted.frameLength > 0 else { return }
            let at = time.pointee.mFlags.contains(.hostTimeValid) ? AVAudioTime.seconds(forHostTime: time.pointee.mHostTime) : AVAudioTime.seconds(forHostTime: mach_absolute_time())
            heard(Array(UnsafeBufferPointer(start: out, count: Int(converted.frameLength))), at)
        }
        guard made == noErr, proc != nil else { return nil }
        guard AudioDeviceStart(device, proc) == noErr else { close(); return nil }
    }

    func close() {
        guard let proc else { return }
        AudioDeviceStop(device, proc)
        AudioDeviceDestroyIOProcID(device, proc)
        self.proc = nil
    }
}

// State is confined to `queue` or guarded by `lock`. Sound arrives on `sounds`, which never waits for `queue`.
/// Collects 16 kHz mono sound from the chosen microphone.
final class Microphone: @unchecked Sendable {
    private struct NoInput: LocalizedError { var errorDescription: String? { "No microphone found." } }
    private let queue = DispatchQueue(label: "microphone", qos: .userInteractive)  // Starting audio hardware can block, so never on main.
    private let sounds = DispatchQueue(label: "microphone sound", qos: .userInteractive)
    private let lock = NSLock()
    private var source: Source?, helper: Source?
    private var engine: AVAudioEngine?
    private var observer: Any?
    private var device = "", isOn = false, isWarm = false, round = 0, restarts = 0
    // Guarded by `lock`.
    private var fresh: [Float] = []
    private var smoothed: Float = 0
    private var turn = Turn(), gotSound = false

    /// Who's being listened to while Bluetooth earbuds wake up.
    private struct Turn { var isHelped = false, realSince: Double?, quiet = 0.0, until = 0.0 }

    /// A microphone that was just turned on sends a blip and then nothing, for up to 0.2 seconds. That gap isn't a quiet room, so it's left out.
    struct WakeUp {
        private var held: [Float] = [], good = 0, seen = 0, isDone = false
        mutating func pass(_ chunk: [Float]) -> [Float] {
            if isDone { return chunk }
            held += chunk
            // In steps of 10 ms: 6 of them in a row have to be more than nothing.
            while held.count - good >= 160 {
                let part = held[good..<good + 160]
                seen += 160
                if (part.reduce(0) { $0 + $1 * $1 } / 160).squareRoot() > 0.00018 { good += 160 } else { held.removeFirst(good + 160); good = 0 }
                if good >= 960 || seen >= 8000 { isDone = true; defer { held = [] }; return held }
            }
            return []
        }
    }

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
    /// For checks: always the slower way.
    nonisolated(unsafe) static var isSlow = false

    func start(device: String) async throws {
        if let feed = Self.feed { _ = feed(); feedIsOn = true; return }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                // It started listening when the key went down, and that sound counts.
                let keeps = self.isWarm && self.isOn && self.device == device
                self.isWarm = false
                if keeps, self.source != nil || self.engine != nil { return done.resume() }
                if !keeps { self.tearDown(); self.clear() }
                self.device = device
                done.resume(with: Result { try self.run() })
            }
        }
    }

    /// The talk key just went down, but it could still be the start of another shortcut. Listens already, so the first word isn't lost.
    func warm(device: String) {
        guard Self.feed == nil else { return }
        queue.async {
            guard !self.isOn else { return }
            self.clear()
            self.device = device
            self.isWarm = true
            // Turning on earbuds changes how music sounds in them, so they wait until it's sure.
            do { try self.run(onlyHelper: true) } catch { self.tearDown(); self.isWarm = false }
        }
    }

    /// It was another shortcut. Whatever was heard is thrown away.
    func cool() { queue.async { if self.isWarm { self.isWarm = false; self.tearDown(); self.clear() } } }

    func stop() { feedIsOn = false; queue.async { self.isWarm = false; self.tearDown(); self.lock.withLock { self.smoothed = 0 } } }

    private func clear() { lock.withLock { fresh = []; smoothed = 0 } }

    private func tearDown() {
        round += 1
        isOn = false
        source?.close()
        helper?.close()
        (source, helper) = (nil, nil)
        // Sound that was already on its way is dropped here, not mixed into the next time.
        sounds.sync {}
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func chosen() -> AudioDeviceID? {
        let id = (device.isEmpty ? nil : AudioDevices.inputs().first { $0.uid == device }?.id) ?? AudioDevices.current
        return id == 0 ? nil : id
    }

    private func run(onlyHelper: Bool = false) throws {
        guard let id = chosen() else { throw NoInput() }
        let isEarbuds = AudioDevices.isBluetooth(id), mine = round
        if helper == nil {
            // Bluetooth sends nothing but silence at first, sometimes for more than a second. The Mac's own microphone hears the first words.
            let mac = isEarbuds && device.isEmpty ? AudioDevices.builtIn : nil
            lock.withLock { turn = Turn(isHelped: mac != nil); gotSound = false }
            if let mac { var wake = WakeUp(); helper = Source(mac, on: sounds) { [weak self] in let end = $1 + Double($0.count) / 16000, s = wake.pass($0); if !s.isEmpty { self?.helped(s, end - Double(s.count) / 16000) } } }
            if helper == nil { lock.withLock { turn.isHelped = false } }
        }
        isOn = true
        restarts = 0
        if onlyHelper, isEarbuds { return }
        var wake = WakeUp()
        source = Source(id, on: sounds) { [weak self] in
            let end = $1 + Double($0.count) / 16000, s = wake.pass($0)
            if s.isEmpty { self?.lock.withLock { self?.gotSound = true } } else { self?.heard(s, end - Double(s.count) / 16000) }
        }
        guard let source, !Self.isSlow else { source?.close(); source = nil; return try runEngine() }
        let rate = source.rate
        // Earbuds were taken out, or a new microphone was plugged in.
        func look() {
            guard round == mine, self.source === source, isOn else { return }
            let now = chosen(), isSame = now == source.device && AudioDevices.get(source.device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, Float64(0)) ?? rate == rate
            if !isSame { again() } else if !lock.withLock({ gotSound }), Date().timeIntervalSince(began) > 1.2, helper == nil {
                // Nothing at all came in, so this one gets the slower way.
                source.close()
                self.source = nil
                try? runEngine()
                return
            }
            queue.asyncAfter(deadline: .now() + 0.5) { look() }
        }
        let began = Date()
        queue.asyncAfter(deadline: .now() + 0.5) { look() }
    }

    private func again() {
        let warm = isWarm
        tearDown()
        isWarm = warm
        try? run(onlyHelper: warm)
    }

    /// The slower way, which knows every kind of microphone.
    private func runEngine() throws {
        let engine = AVAudioEngine()
        if !device.isEmpty, var id = AudioDevices.inputs().first(where: { $0.uid == device })?.id, let unit = engine.inputNode.audioUnit {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let input = engine.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, input.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { tearDown(); throw NoInput() }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: input) { [weak self] chunk, time in
            let capacity = AVAudioFrameCount(Double(chunk.frameLength) * 16000 / input.sampleRate) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var used = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = used ? .noDataNow : .haveData
                used = true
                return chunk
            }
            guard let data = converted.floatChannelData?[0], converted.frameLength > 0 else { return }
            self?.heard(Array(UnsafeBufferPointer(start: data, count: Int(converted.frameLength))), AVAudioTime.seconds(forHostTime: time.isHostTimeValid ? time.hostTime : mach_absolute_time()))
        }
        self.engine = engine
        // Plugging in headphones stops the engine. Carry on with the new device.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async {
                guard let self, self.engine === engine, !engine.isRunning else { return }
                // Picking a microphone while earbuds are in looks like a change too. Starting over each time would never end.
                self.engineAgain()
            }
        }
        engine.prepare()
        do { try engine.start() } catch { tearDown(); throw error }
        // It can say it's running and still send nothing.
        lock.withLock { gotSound = false }
        queue.asyncAfter(deadline: .now() + 0.6) { [weak self, weak engine] in
            guard let self, let engine, self.engine === engine, !self.lock.withLock({ self.gotSound }) else { return }
            self.engineAgain()
        }
    }

    private func engineAgain() {
        guard restarts < 4 else { return }
        restarts += 1
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        try? runEngine()
    }

    // MARK: Sound coming in

    /// From the chosen microphone.
    private func heard(_ chunk: [Float], _ at: Double) {
        var isDone = false
        lock.withLock {
            gotSound = true
            guard turn.isHelped else {
                // What the Mac's microphone already heard isn't needed twice.
                let extra = turn.until > at ? min(chunk.count, Int((turn.until - at) * 16000)) : 0
                return append(chunk.dropFirst(extra))
            }
            let end = at + Double(chunk.count) / 16000
            if turn.realSince == nil, chunk.contains(where: { abs($0) > 1e-6 }) { turn.realSince = end }
            // They're awake. It changes over in a quiet moment, so no word is cut in two.
            guard let since = turn.realSince, turn.until > 0, turn.quiet > 0.12 || end - since > 2.5 else { return }
            turn.isHelped = false
            isDone = true
            let extra = turn.until > at ? min(chunk.count, Int((turn.until - at) * 16000)) : 0
            append(chunk.dropFirst(extra))
        }
        if isDone { let mine = helper; queue.async { [weak self] in if let self, self.helper === mine { self.helper?.close(); self.helper = nil } } }
    }

    /// From the Mac's own microphone, while earbuds wake up.
    private func helped(_ chunk: [Float], _ at: Double) {
        lock.withLock {
            guard turn.isHelped else { return }
            turn.until = at + Double(chunk.count) / 16000
            turn.quiet = loudness(chunk[...]) < 0.006 ? turn.quiet + Double(chunk.count) / 16000 : 0
            append(chunk[...])
        }
    }

    /// For checks: the same talking from the Mac's microphone, and from earbuds that are silent until they wake up and always a little `late`.
    static func pretendEarbuds(_ voice: [Float], wakes: Double, late: Double) -> [Float] {
        let m = Microphone()
        m.turn = Turn(isHelped: true)
        var bud = 0
        for at in stride(from: 0, to: voice.count, by: 170) {
            m.helped(Array(voice[at..<min(voice.count, at + 170)]), Double(at) / 16000)
            while bud + 320 <= at + 170 - Int(late * 16000) {
                m.heard(Double(bud) / 16000 < wakes ? [Float](repeating: 0, count: 320) : Array(voice[bud..<bud + 320]), Double(bud) / 16000)
                bud += 320
            }
        }
        while bud < voice.count { m.heard(Double(bud) / 16000 < wakes ? [Float](repeating: 0, count: min(320, voice.count - bud)) : Array(voice[bud..<min(voice.count, bud + 320)]), Double(bud) / 16000); bud += 320 }
        return m.take()
    }

    private func loudness(_ s: ArraySlice<Float>) -> Float { s.isEmpty ? 0 : (s.reduce(0) { $0 + $1 * $1 } / Float(s.count)).squareRoot() }

    /// Only with the lock.
    private func append(_ chunk: ArraySlice<Float>) {
        guard !chunk.isEmpty else { return }
        // Map roughly -50...-15 dB to 0...1, rising fast and falling slowly, however long the chunk is.
        let target = max(0, min(1, (20 * log10(max(loudness(chunk), 1e-6)) + 50) / 35)), chunks = Float(chunk.count) / 1600
        fresh.append(contentsOf: chunk)
        smoothed += (target - smoothed) * (1 - pow(target > smoothed ? 0.4 : 0.85, chunks))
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

    /// The Mac's current microphone.
    static var current: AudioDeviceID { AudioDevices.get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)) ?? 0 }
    static func isBluetooth(_ id: AudioDeviceID) -> Bool { [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(get(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) ?? 0) }
    /// The microphone inside the Mac, if it has one.
    static var builtIn: AudioDeviceID? { inputs().first { get($0.id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn }?.id }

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
