import AVFoundation

/// Reads sound out of any audio or video file and transcribes it a stretch at a time, so long files don't fill memory.
enum SoundFile {
    @MainActor
    static func transcribe(_ url: URL, update: @escaping @MainActor (String, Double) -> Void) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw NSError(domain: "iMutter", code: 1, userInfo: [NSLocalizedDescriptionKey: "It has no sound."]) }
        let length = try await asset.load(.duration).seconds
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        var waiting: [Float] = [], text = "", done = 0
        while true {
            try Task.checkCancellation()
            let buffer = await Task.detached { output.copyNextSampleBuffer() }.value
            if let buffer, let block = CMSampleBufferGetDataBuffer(buffer) {
                var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: part.count * 4, destination: &part)
                waiting += part
                if waiting.count < 16000 * 14 { continue }
            }
            if waiting.isEmpty { break }
            let isLast = buffer == nil, cut = isLast ? waiting.count : quietest(waiting)
            let words = try await SpeechEngine.shared.transcribe(Array(waiting.prefix(cut)))
            waiting.removeFirst(cut)
            done += cut
            if !words.isEmpty { text = Phrase.join(text, words) }
            update(text, length > 0 ? min(Double(done) / 16000 / length, 1) : 0)
            if isLast { break }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
    }

    /// The quietest moment between 7 and 14 seconds in, so words aren't split.
    private static func quietest(_ s: [Float]) -> Int {
        let step = 3200
        return stride(from: 16000 * 7, to: s.count - step, by: step / 2).min { a, b in s[a..<a + step].reduce(0) { $0 + $1 * $1 } < s[b..<b + step].reduce(0) { $0 + $1 * $1 } }.map { $0 + step / 2 } ?? s.count
    }
}
