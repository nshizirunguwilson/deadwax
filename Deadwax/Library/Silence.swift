import AVFoundation

/// Finds where the sound of a song really starts and ends. The file is only read, never cut.
nonisolated enum Silence {
    /// This far below the loudest part counts as silence, so a quiet recording is not mistaken for one.
    private static let quiet = Float(pow(10, -45.0 / 20))
    /// Kept around the sound, so a soft first breath or a last echo stays.
    private static let before = 0.1, after = 0.35
    private static let window = 0.02

    /// The first and last moment of sound, in seconds. Nil when the file cannot be read.
    static func edges(_ url: URL, loudness: Data) -> (head: Double, tail: Double)? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        let hertz = file.processingFormat.sampleRate, total = file.length, length = Double(total) / hertz
        let chunk = Int64(hertz * 4), size = Int(hertz * window)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk)) else { return nil }

        /// How loud each window of four seconds is.
        func levels(from start: Int64) -> [Float]? {
            file.framePosition = start
            buffer.frameLength = 0
            guard (try? file.read(into: buffer, frameCount: AVAudioFrameCount(min(chunk, total - start)))) != nil, let sound = buffer.floatChannelData else { return nil }
            let n = Int(buffer.frameLength), channels = Int(file.processingFormat.channelCount)
            return stride(from: 0, to: n, by: size).map { a in
                let b = min(n, a + size)
                return (0..<channels).map { c in
                    var sum: Float = 0
                    for i in a..<b { sum += sound[c][i] * sound[c][i] }
                    return (sum / Float(b - a)).squareRoot()
                }.max() ?? 0
            }
        }

        // The loudness curve already knows where the loudest part is.
        let peakStep = loudness.enumerated().max { $0.element < $1.element }?.offset ?? 0
        let at = loudness.isEmpty ? 0 : total * Int64(peakStep) / Int64(loudness.count)
        guard let loudest = levels(from: max(0, min(at, total - chunk)))?.max(), loudest > 1e-5 else { return (0, length) }
        let floor = loudest * quiet

        var head: Double?, position: Int64 = 0
        while head == nil, position < total {
            guard let v = levels(from: position), !v.isEmpty else { return nil }
            if let i = v.firstIndex(where: { $0 > floor }) { head = Double(position) / hertz + Double(i) * window }
            position += chunk
        }
        var tail: Double?, end = total
        while tail == nil, end > 0 {
            let start = max(0, end - chunk)
            guard let v = levels(from: start) else { return nil }
            // The first chunk from the end may reach into the one read before. Sound there was ruled out already.
            if let i = v.lastIndex(where: { $0 > floor }) { tail = Double(start) / hertz + Double(i + 1) * window }
            end = start
        }
        guard let head, let tail, tail > head else { return (0, length) }
        return (max(0, head - before), min(length, tail + after))
    }

    /// Reads the songs that came in before this was kept, a few at a time.
    @concurrent static func edges(of songs: [Song]) async -> [UUID: (head: Double, tail: Double)] {
        var found: [UUID: (head: Double, tail: Double)] = [:]
        for s in songs where !Task.isCancelled { found[s.id] = edges(Shelf.music(s.file), loudness: s.loudness) ?? (0, s.duration) }
        return found
    }
}
