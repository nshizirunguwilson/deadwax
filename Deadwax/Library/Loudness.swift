import AVFoundation

/// Measures how loud a song is from start to end.
nonisolated enum Loudness {
    static let steps = 600

    static func measure(_ url: URL) throws -> Data {
        let file = try AVAudioFile(forReading: url)
        let total = file.length
        guard total > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 65_536) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var sums = [Double](repeating: 0, count: steps), counts = [Double](repeating: 0, count: steps)
        var position: Int64 = 0
        while position < total {
            try file.read(into: buffer)
            let n = Int(buffer.frameLength)
            guard n > 0, let samples = buffer.floatChannelData?[0] else { break }
            // Every eighth sample is plenty for a loudness curve.
            for i in stride(from: 0, to: n, by: 8) {
                let step = min(steps - 1, Int((position + Int64(i)) * Int64(steps) / total))
                let v = Double(samples[i])
                sums[step] += v * v
                counts[step] += 1
            }
            position += Int64(n)
        }
        let rms = zip(sums, counts).map { $1 > 0 ? ($0 / $1).squareRoot() : 0 }
        let peak = max(rms.max() ?? 0, 1e-6)
        return Data(rms.map { UInt8(min(255, $0 / peak * 255)) })
    }

    /// Squeezes the curve into a number of bars, each 0 to 1.
    static func bars(_ data: Data, count: Int) -> [Double] {
        guard !data.isEmpty, count > 0 else { return Array(repeating: 0, count: max(count, 0)) }
        let v = [UInt8](data)
        let raw = (0..<count).map { i -> Double in
            let a = i * v.count / count, b = max(a + 1, (i + 1) * v.count / count)
            return v[a..<min(b, v.count)].reduce(0) { $0 + Double($1) } / Double(b - a) / 255
        }
        let peak = max(raw.max() ?? 1, 0.001)
        return raw.map { pow($0 / peak, 0.8) }
    }
}
