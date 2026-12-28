import AVFoundation

/// Turns any audio or video file into text. It reads ahead while earlier parts are being understood, so long files are quick and don't fill memory.
enum SoundFile {
    struct Trouble: LocalizedError { let errorDescription: String? }
    private static let rate = 16000

    /// Decodes on its own thread, one stretch of up to 15 seconds at a time. That's what the speech model reads at once.
    private final class Decoder: @unchecked Sendable {
        let reader: AVAssetReader, output: AVAssetReaderOutput
        init(_ asset: AVURLAsset, _ tracks: [AVAssetTrack]) throws {
            reader = try AVAssetReader(asset: asset)
            output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
            guard reader.canAdd(output) else { throw Trouble(errorDescription: "This kind of file can’t be read.") }
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        }

        func run(_ give: AsyncThrowingStream<[Float], Error>.Continuation) {
            var waiting: [Float] = []
            while !Task.isCancelled, let buffer = output.copyNextSampleBuffer() {
                if let block = CMSampleBufferGetDataBuffer(buffer) {
                    var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: part.count * 4, destination: &part)
                    waiting += part
                }
                if waiting.count >= rate * 15 { give.yield(waiting); waiting = [] }
            }
            if Task.isCancelled { reader.cancelReading(); return give.finish(throwing: CancellationError()) }
            if !waiting.isEmpty { give.yield(waiting) }
            reader.status == .failed ? give.finish(throwing: reader.error ?? CocoaError(.fileReadCorruptFile)) : give.finish()
        }
    }

    /// The whole text so far and how far along it is, every time there's more.
    static func transcribe(_ url: URL, update: @escaping @MainActor (String, Double) -> Void) async throws {
        guard SpeechEngine.isDownloaded else { throw Trouble(errorDescription: "The speech model isn’t downloaded yet. Open Settings to get it.") }
        var asset = AVURLAsset(url: url), tracks: [AVAssetTrack]
        do {
            do { tracks = try await asset.loadTracks(withMediaType: .audio) } catch {
                // The name can be wrong, or say nothing, so this goes by what's inside.
                guard let kind = kind(url) else { throw error }
                asset = AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: kind])
                tracks = try await asset.loadTracks(withMediaType: .audio)
            }
        } catch { throw Trouble(errorDescription: "This kind of file can’t be read. MP3, M4A, WAV, MP4 and MOV work.") }
        guard let track = tracks.first else { throw Trouble(errorDescription: "It has no sound.") }
        let length = try await asset.load(.duration).seconds, decoder = try Decoder(asset, [track])
        let (parts, give) = AsyncThrowingStream<[Float], Error>.makeStream()
        let work = Task.detached(priority: .userInitiated) { decoder.run(give) }
        defer { work.cancel() }
        try await withTaskCancellationHandler {
            var text = "", waiting: [Float] = [], done = 0, since = 0
            func add(_ words: String, _ count: Int) async {
                waiting.removeFirst(min(count, waiting.count))
                done += count
                if !words.isEmpty {
                    // A few sentences make a paragraph.
                    let ends = text.last.map { ".?!".contains($0) } ?? false
                    if ends, since > 420 { text += "\n\n" + words; since = 0 } else { text = Phrase.join(text, words) }
                    since += words.count
                }
                await update(text, length.isFinite && length > 0 ? min(Double(done) / Double(rate) / length, 1) : 0)
            }
            // Silence can make the model hear words that aren't there.
            func isQuiet(_ part: ArraySlice<Float>) -> Bool { !part.contains { abs($0) >= 0.002 } }
            for try await part in parts {
                waiting += part
                while waiting.count >= rate * 15 {
                    try Task.checkCancellation()
                    let now = waiting.prefix(rate * 15 - 1600)
                    if isQuiet(now) { await add("", now.count); continue }
                    let heard = try await SpeechEngine.shared.sentences(Array(now))
                    if let whole = heard.whole {
                        // Up to the last whole sentence. What comes after it is read again with the rest of its own.
                        await add(whole.text, quietest(waiting, whole.from, max(whole.to, whole.from + 0.1)))
                    } else {
                        let cut = quietest(waiting, 9, 14.9)
                        await add(try await SpeechEngine.shared.transcribe(Array(waiting.prefix(cut))), cut)
                    }
                }
            }
            if !waiting.isEmpty { await add(isQuiet(waiting[...]) ? "" : try await SpeechEngine.shared.transcribe(waiting), waiting.count) }
        } onCancel: { work.cancel() }
    }

    /// What a file is, from its first few letters.
    private static func kind(_ url: URL) -> String? {
        guard let file = try? FileHandle(forReadingFrom: url), let start = try? file.read(upToCount: 12), start.count == 12 else { return nil }
        func has(_ s: String, at i: Int = 0) -> Bool { start.dropFirst(i).starts(with: s.utf8) }
        if has("ftyp", at: 4) { return "video/mp4" }
        if has("RIFF") { return "audio/wav" }
        if has("OggS") { return "audio/ogg" }
        if has("fLaC") { return "audio/flac" }
        if has("FORM") { return "audio/aiff" }
        if has("ID3") || (start[0] == 0xFF && start[1] & 0xE0 == 0xE0) { return start[0] == 0xFF && start[1] & 0xF6 == 0xF0 ? "audio/aac" : "audio/mpeg" }
        return nil
    }

    /// The quietest moment between two times, so words aren't split.
    private static func quietest(_ s: [Float], _ from: Double, _ to: Double) -> Int {
        let step = 160, first = Int(from * 100), last = min(Int(to * 100), s.count / step), size = min(10, last - first)
        guard size > 0 else { return min(max(Int(from * Double(rate)), 1), s.count) }
        let loud = (first..<last).map { i in s[i * step..<(i + 1) * step].reduce(Float(0)) { $0 + $1 * $1 } }
        var sum = loud[..<size].reduce(0, +), best = sum, at = 0
        for i in size..<max(loud.count, size) {
            sum += loud[i] - loud[i - size]
            if sum < best { best = sum; at = i - size + 1 }
        }
        return max((first + at + size / 2) * step, 1)
    }
}
