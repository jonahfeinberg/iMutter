import AudioToolbox
import CoreAudio
import Foundation

/// Mutes the whole Mac while the person talks, whatever app is in front, and puts the sound back afterwards.
@MainActor
enum Hush {
    private struct Held: Codable { var device: String; var volume: Double? }
    private static let key = "hushed"
    private static var held: Held?, waiting: Task<Void, Never>?
    /// For checks: says why nothing was muted.
    static var isOn: Bool { held != nil }

    /// `after` is how long iMutter's own sound still needs.
    static func begin(after seconds: Double = 0) {
        waiting?.cancel()
        waiting = nil
        // Checks that play a recording don't touch the real sound.
        guard Settings.shared.choices.mutesMac, held == nil, Microphone.feed == nil || Music.always else { return }
        guard seconds > 0 else { return mute() }
        waiting = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { mute() } }
    }

    static func end() {
        waiting?.cancel()
        waiting = nil
        guard let was = held else { return }
        held = nil
        UserDefaults.standard.removeObject(forKey: key)
        restore(was)
    }

    /// If iMutter quit in the middle of listening, the Mac would stay silent.
    static func recover() {
        guard let data = UserDefaults.standard.data(forKey: key), let was = try? JSONDecoder().decode(Held.self, from: data) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        restore(was)
    }

    private static func mute() {
        // With headphones the microphone doesn't hear it, so it can go on.
        // In a call, the other person would go silent.
        guard held == nil, Music.always || !AudioDevices.wearingHeadphones && !Music.isInCall, !Music.isMuted, let device = Music.outputName else { return }
        if Music.setMuted(true) { keep(.init(device: device)) } else if let now = Music.volume, now > 0, Music.setVolume(0) { keep(.init(device: device, volume: now)) }
    }

    private static func keep(_ new: Held) { held = new; UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: key) }

    /// The speakers it was, even if other ones are in use by now. Leaves them alone if someone changed them meanwhile.
    private static func restore(_ was: Held) {
        guard let id = Music.outputs.first(where: { AudioDevices.string($0, kAudioDevicePropertyDeviceUID) == was.device }) else { return }
        if let volume = was.volume {
            if AudioDevices.get(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, Float32(0)) == 0 { _ = AudioDevices.set(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, Float32(volume)) }
        } else { _ = AudioDevices.set(id, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, UInt32(0)) }
    }
}
