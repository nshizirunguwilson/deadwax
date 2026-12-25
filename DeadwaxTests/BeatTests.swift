import AVFoundation
import Testing
@testable import Deadwax

struct BeatTests {
    /// Eight seconds with a low thump every half second, and a high tick in between.
    private func drums() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 8)!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) {
            let t = Double(i) / 44100, a = t.truncatingRemainder(dividingBy: 0.5), b = (t + 0.25).truncatingRemainder(dividingBy: 0.5)
            let v = Float(0.6 * sin(2 * .pi * 70 * t) * exp(-a * 25) + 0.2 * sin(2 * .pi * 7000 * t) * exp(-b * 40))
            buffer.floatChannelData![0][i] = v
            buffer.floatChannelData![1][i] = v
        }
        try file.write(from: buffer)
        return url
    }

    @Test func barsJumpOnTheBeat() throws {
        let beat = try #require(Beat.read(try drums()))
        for k in 2..<14 {
            let hit = Double(k) * 0.5
            #expect(beat.levels(at: hit + 0.04)[0] > 0.7, "bass at \(hit)")
            #expect(beat.levels(at: hit - 0.07)[0] < 0.35, "bass before \(hit)")
            #expect(beat.levels(at: hit + 0.29)[4] > 0.7, "treble after \(hit)")
            #expect(beat.levels(at: hit + 0.18)[4] < 0.35, "treble before its tick at \(hit)")
        }
        #expect(beat.levels(at: 99) == [0, 0, 0, 0, 0])
        #expect(beat.levels(at: -1).count == Beat.bars)
    }
    @Test func brokenFileHasNoBeat() {
        #expect(Beat.read(URL(fileURLWithPath: "/nowhere.mp3")) == nil)
    }
}
