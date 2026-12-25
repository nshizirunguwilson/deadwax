import Accelerate
import AVFoundation

/// How strong the bass, the treble and what lies between are at every moment of a song. The small bars move by it.
nonisolated struct Beat: Sendable {
    /// Moments a second.
    static let rate = 30.0
    /// Where each bar starts and ends, in hertz. The first is the kick drum.
    private static let edges: [Double] = [40, 120, 350, 1100, 4000, 12000]
    static let bars = edges.count - 1

    /// One curve for each bar, from 0 to 1.
    private let curves: [[Float]]

    /// How high the bars are at a time in the song.
    func levels(at time: Double) -> [Double] {
        let x = max(0, time * Self.rate), i = Int(x), part = x - Double(i)
        return curves.map { c in
            guard i < c.count else { return 0 }
            let a = Double(c[i]), b = Double(c[min(i + 1, c.count - 1)])
            return a + (b - a) * part
        }
    }

    /// Listens through the whole file. Nil when it cannot be read or the work was cancelled.
    static func read(_ url: URL) -> Beat? {
        let size = 2048, half = size / 2
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 65_536),
              let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self) else { return nil }
        let hertz = file.processingFormat.sampleRate, channels = Int(file.processingFormat.channelCount)
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        let bins = (0..<bars).map { b -> Range<Int> in
            let from = min(max(1, Int((edges[b] * Double(size) / hertz).rounded())), half - 1)
            return from..<min(max(from + 1, Int((edges[b + 1] * Double(size) / hertz).rounded())), half)
        }

        var raw = [[Float]](repeating: [], count: bars)
        // Starts with half a window of silence, so each moment sits in the middle of what is measured.
        var waiting = [Float](repeating: 0, count: half), first = 0, moment = 0
        var real = [Float](repeating: 0, count: half), imaginary = real, power = real
        var ended = false
        while !ended {
            if Task.isCancelled { return nil }
            buffer.frameLength = 0
            if file.framePosition < file.length { try? file.read(into: buffer) }
            let n = Int(buffer.frameLength)
            if n > 0, let sound = buffer.floatChannelData {
                var mono = Array(UnsafeBufferPointer(start: sound[0], count: n))
                if channels > 1 { vDSP.add(mono, UnsafeBufferPointer(start: sound[1], count: n), result: &mono) }
                waiting += mono
            } else {
                waiting += [Float](repeating: 0, count: half)
                ended = true
            }
            while true {
                let at = Int(Double(moment) * hertz / rate) - first
                guard at + size <= waiting.count else { break }
                let piece = vDSP.multiply(waiting[at..<(at + size)], window)
                real.withUnsafeMutableBufferPointer { r in
                    imaginary.withUnsafeMutableBufferPointer { i in
                        var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                        piece.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                        fft.forward(input: split, output: &split)
                        vDSP.squareMagnitudes(split, result: &power)
                    }
                }
                for b in 0..<bars { raw[b].append(vDSP.mean(power[bins[b]]).squareRoot()) }
                moment += 1
            }
            let used = min(waiting.count, max(0, Int(Double(moment) * hertz / rate) - first))
            waiting.removeFirst(used)
            first += used
        }
        return Beat(curves: raw.map(shape))
    }

    /// Turns loudness into movement: each hit is measured against the two seconds around it, so a loud song still dips between beats.
    private static func shape(_ raw: [Float]) -> [Float] {
        let peak = vDSP.maximum(raw)
        guard peak > 1e-4 else { return raw.map { _ in 0 } }
        let high = around(raw), low = around(raw.map { -$0 }).map { -$0 }
        var last: Float = 0
        return raw.indices.map { i in
            let span = high[i] - low[i]
            // A steady tone has no beat, and a quiet part stays lower than a loud one.
            let hit = span > high[i] * 0.05 ? (raw[i] - low[i]) / span : 0
            let now = hit * min(1, (high[i] / peak * 1.6).squareRoot())
            // Up at once, down gently.
            last = max(now, last * 0.78)
            return last
        }
    }

    /// The highest value within a second either side.
    private static func around(_ v: [Float]) -> [Float] {
        let reach = Int(rate), edge = [Float](repeating: -.greatestFiniteMagnitude, count: reach)
        var out = [Float](repeating: 0, count: v.count)
        vDSP_vswmax(edge + v + edge, 1, &out, 1, vDSP_Length(v.count), vDSP_Length(reach * 2 + 1))
        return out
    }
}
