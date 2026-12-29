import CoreML
import Foundation

/// Tells the person's voice from other people's. Runs entirely on this Mac.
actor Voice {
    static let shared = Voice()
    static let modelName = "wespeaker_v2.mlmodelc"
    private static let file = Paths.root.appending(path: "voice.json")
    struct Profile: Codable { var print: [Float]; var spread: Float }

    private var model: MLModel?
    func unload() { model = nil }
    private var profile: Profile? = (try? Data(contentsOf: Voice.file)).flatMap { try? JSONDecoder().decode(Profile.self, from: $0) }
    var isTaught: Bool { profile != nil }
    static var hasModel: Bool { FileManager.default.fileExists(atPath: Paths.voice.appending(path: modelName).path) }

    /// A "fingerprint" of whoever is speaking.
    private func print(of samples: [Float]) -> [Float]? {
        if model == nil {
            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            model = try? MLModel(contentsOf: Paths.voice.appending(path: Self.modelName), configuration: config)
        }
        let length = 160_000, frames = 589
        guard let model, !samples.isEmpty,
              let wave = try? MLMultiArray(shape: [3, NSNumber(value: length)], dataType: .float32),
              let mask = try? MLMultiArray(shape: [3, NSNumber(value: frames)], dataType: .float32) else { return nil }
        let w = wave.dataPointer.assumingMemoryBound(to: Float.self), m = mask.dataPointer.assumingMemoryBound(to: Float.self)
        // Short clips are repeated to fill the ten seconds the model expects.
        for i in 0..<length * 3 { w[i] = i < length ? samples[i % samples.count] : 0 }
        for i in 0..<frames * 3 { m[i] = i < frames ? 1 : 0 }
        guard let input = try? MLDictionaryFeatureProvider(dictionary: ["waveform": wave, "mask": mask]),
              let out = try? model.prediction(from: input).featureValue(for: "embedding")?.multiArrayValue else { return nil }
        let raw = (0..<256).map { out[[0, NSNumber(value: $0)]].floatValue }
        let size = raw.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return size > 0 ? raw.map { $0 / size } : nil
    }

    private static func distance(_ a: [Float], _ b: [Float]) -> Float { 1 - zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }

    /// Learns from several seconds of speech, cut into pieces so it knows how much this voice varies.
    func learn(_ speech: [Float]) -> Bool {
        let piece = 32000
        let prints = stride(from: 0, to: speech.count - piece + 1, by: piece).compactMap { print(of: Array(speech[$0..<$0 + piece])) }
        guard prints.count >= 3 else { return false }
        var mean = (0..<prints[0].count).map { i in prints.reduce(0) { $0 + $1[i] } / Float(prints.count) }
        let size = mean.reduce(0) { $0 + $1 * $1 }.squareRoot()
        mean = mean.map { $0 / size }
        let made = Profile(print: mean, spread: prints.map { Self.distance($0, mean) }.max() ?? 0)
        profile = made
        try? JSONEncoder().encode(made).write(to: Self.file, options: .atomic)
        return true
    }

    func forget() { profile = nil; try? FileManager.default.removeItem(at: Self.file) }

    /// Short clips say less about who's talking, so they get more benefit of the doubt.
    func isMe(_ samples: [Float]) -> Bool {
        guard let profile, let other = print(of: samples) else { return true }
        return Self.distance(profile.print, other) < max(0.42, min(0.65, profile.spread + 0.22)) + (samples.count < 24000 ? 0.08 : 0)
    }
}
