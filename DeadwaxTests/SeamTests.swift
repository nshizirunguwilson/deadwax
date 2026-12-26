import AVFoundation
import Testing
@testable import Deadwax

@Suite(.serialized) struct SeamTests {
    /// A soft tone with silence around it, in the app's own folder.
    private func tone(_ before: Double, _ sound: Double, _ after: Double, artist: String = "N", level: Float = 0.01) throws -> Song {
        let id = UUID(), file = id.uuidString + ".wav", url = Shelf.music(file)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let n = Int((before + sound + after) * 44100)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buffer.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {
            let t = Double(i) / 44100, on = t >= before && t < before + sound
            for c in 0..<2 { buffer.floatChannelData![c][i] = on ? level * Float(sin(2 * .pi * 220 * t)) : level / 2000 * Float(i % 2) }
        }
        do { let f = try AVAudioFile(forWriting: url, settings: format.settings); try f.write(from: buffer) }
        let loudness = try Loudness.measure(url), e = try #require(Silence.edges(url, loudness: loudness))
        return Song(id: id, file: file, originalName: file, bytes: 1, title: file, artist: artist, duration: Double(n) / 44100, loudness: loudness, head: e.head, tail: e.tail)
    }

    private func room(_ songs: [Song]) -> (Player, Library) {
        let t = FileManager.default.temporaryDirectory, l = Library(file: t.appendingPathComponent(UUID().uuidString + ".json"))
        songs.forEach(l.add)
        return (Player(library: l, session: t.appendingPathComponent(UUID().uuidString + ".json"), settings: UserDefaults(suiteName: UUID().uuidString)!), l)
    }
    private func clean(_ p: Player, _ songs: [Song]) { p.pause(); for s in songs { try? FileManager.default.removeItem(at: Shelf.music(s.file)) } }
    /// Seconds until something is true.
    private func wait(_ most: Double = 8, until done: () -> Bool) async -> Double {
        let start = Date()
        while !done(), Date().timeIntervalSince(start) < most { try? await Task.sleep(for: .milliseconds(10)) }
        return Date().timeIntervalSince(start)
    }

    @Test func findsWhereSoundStartsAndEnds() throws {
        for level: Float in [0.01, 0.5] {
            for (a, b, c) in [(2.0, 6.0, 9.5), (0, 5, 0), (0, 3, 12), (11, 1, 0)] {
                let s = try tone(a, b, c, level: level); defer { try? FileManager.default.removeItem(at: Shelf.music(s.file)) }
                #expect(abs(s.head! - max(0, a - 0.1)) < 0.05, "head \(a) \(b) \(c)")
                #expect(abs(s.tail! - min(a + b + c, a + b + 0.35)) < 0.05, "tail \(a) \(b) \(c)")
            }
        }
        #expect(Silence.edges(URL(fileURLWithPath: "/nowhere.mp3"), loudness: Data()) == nil)
    }
    @Test func plansTheSeam() {
        func song(_ head: Double, _ tail: Double, _ long: Double, _ artist: String = "N", loud: UInt8 = 200) -> Song {
            Song(file: "", originalName: "", bytes: 1, title: "", artist: artist, duration: long, loudness: Data([loud, loud]), head: head, tail: tail)
        }
        let a = song(2, 251, 265), b = song(3, 268, 275)
        #expect(Seam.after(a, next: b, skips: false, blends: false) == nil)
        #expect(Seam.after(a, next: b, skips: true, blends: false) == Seam(at: 251))
        #expect(Seam.after(a, next: b, skips: false, blends: true) == Seam(at: 247, blend: 4))
        #expect(Seam.after(a, next: nil, skips: true, blends: true) == Seam(at: 251))
        #expect(Seam.after(a, next: song(0, 8, 8), skips: true, blends: true) == Seam(at: 249, blend: 2))
        // A live album runs on. Another artist, or a soft ending, does not.
        let x = song(0, 200, 200, "Live"), y = song(0, 180, 180, "Live")
        #expect(Seam.after(x, next: y, skips: true, blends: true) == Seam(at: 200))
        #expect(Seam.after(x, next: song(0, 180, 180, "Other"), skips: true, blends: true)?.blend == 4)
        #expect(Seam.after(x, next: song(0, 180, 180, "Live", loud: 9), skips: true, blends: true)?.blend == 4)
        for p in [0, 0.25, 0.5, 1] { let v = Seam.volumes(p); #expect(abs(v.old * v.old + v.new * v.new - 1) < 0.001) }
    }
    @Test func skipsTheSilence() async throws {
        let a = try tone(1, 2, 5), b = try tone(2, 3, 1), (p, l) = room([a, b])
        p.play(l.songs, list: "T"); #expect(abs(p.time - a.head!) < 0.1)
        let took = await wait { p.song?.id == b.id }
        #expect(abs(took - (a.tail! - a.head!)) < 0.35); #expect(p.time >= b.head!); #expect(p.leaving == nil); #expect(p.playing)
        // Moved into the silence by hand: it plays.
        p.seek(5.6); try await Task.sleep(for: .seconds(0.3)); #expect(p.playing && p.time > 5.6 && p.song?.id == b.id)
        clean(p, [a, b])
    }
    @Test func offPlaysTheWholeFile() async throws {
        let a = try tone(0.5, 1, 1), b = try tone(1, 1, 0), (p, l) = room([a, b]); p.skipsSilence = false
        p.play(l.songs, list: "T"); #expect(p.time < 0.1)
        let took = await wait { p.song?.id == b.id }
        #expect(took > 2.3 && took < 3.2); clean(p, [a, b])
    }
    @Test func blendsAndLetsGo() async throws {
        let a = try tone(1, 6, 3), b = try tone(1, 8, 1), c = try tone(0, 4, 0, artist: "C"), (p, l) = room([a, b, c]); p.blends = true
        p.play(l.songs, list: "T"); p.seek(4)
        let long = a.sounding / 4, took = await wait { p.song?.id == b.id }
        #expect(abs(took - (a.tail! - long - 4)) < 0.35)
        let old = try #require(p.leaving); #expect(old.isPlaying)
        let faded = await wait { p.leaving == nil }
        #expect(abs(faded - long) < 0.4); #expect(!old.isPlaying); #expect(p.song?.id == b.id); #expect(p.playing)
        // Pausing in the middle of a blend stops both, and only the new song comes back.
        p.seek(b.tail! - 1.1); _ = await wait { p.song?.id == c.id }
        let second = try #require(p.leaving); p.pause(); #expect(p.leaving == nil)
        try await Task.sleep(for: .seconds(0.4)); #expect(!second.isPlaying); #expect(!p.playing)
        p.resume(); #expect(p.song?.id == c.id && p.playing && p.leaving == nil)
        clean(p, [a, b, c])
    }
    /// Closed right after a song change, the app comes back at the start of the new song.
    @Test(arguments: [false, true]) func savesTheNewPlace(blends: Bool) async throws {
        let a = try tone(1, 6, 1), b = try tone(1, 8, 1), c = try tone(0, 4, 0, artist: "C"), t = FileManager.default.temporaryDirectory
        let l = Library(file: t.appendingPathComponent(UUID().uuidString + ".json")), session = t.appendingPathComponent(UUID().uuidString + ".json")
        [a, b, c].forEach(l.add)
        let settings = UserDefaults(suiteName: UUID().uuidString)!
        func reopened() -> Player { Player(library: l, session: session, settings: settings) }
        let p = reopened(); p.blends = blends
        p.play(l.songs, list: "T"); p.seek(5)
        _ = await wait { p.song?.id == b.id }
        var again = reopened(); #expect(again.song?.id == b.id); #expect(abs(again.time - b.head!) < 0.1, "own change: \(again.time)")
        p.seek(4); p.skip()
        again = reopened(); #expect(again.song?.id == c.id); #expect(again.time < 0.1, "Next: \(again.time)")
        // A place in the middle is still kept.
        p.seek(2); p.pause(); #expect(abs(reopened().time - 2) < 0.2)
        p.delete(c); let left = reopened(); #expect(left.song?.id != c.id); #expect(left.time < 1.1, "deleted: \(left.time)")
        clean(p, [a, b, c])
    }
    @Test func sleepAndRepeatDoNotBlend() async throws {
        let a = try tone(0, 2.5, 2), b = try tone(0, 3, 0, artist: "B"), (p, l) = room([a, b]); p.blends = true
        p.play(l.songs, list: "T"); p.setSleep(.endOfSong)
        _ = await wait { !p.playing }
        #expect(p.song?.id == b.id && !p.playing && p.leaving == nil && p.sleep == .off)
        clean(p, [a, b])
    }
    @Test func aDiscStartsPausesAndStartsOver() throws {
        let songs = try (0..<3).map { _ in try tone(0, 3, 0) }, (p, l) = room(songs); defer { clean(p, songs) }
        let walk = l.newPlaylist("Walk", songs: songs.map(\.id)).id
        func tapWalk() { p.tap(songs, list: "Walk", id: walk.uuidString) }
        tapWalk(); #expect(p.playing); #expect(p.song?.id == songs[0].id); #expect(l.playlist(walk)?.played != nil)
        p.skip(); tapWalk(); #expect(!p.playing); #expect(p.song?.id == songs[1].id)
        tapWalk(); #expect(p.playing); #expect(p.song?.id == songs[1].id)
        // Past the last song it starts over.
        p.skip(); p.skip(); #expect(!p.playing); tapWalk(); #expect(p.playing); #expect(p.song?.id == songs[0].id)
        // All songs is mixed. Another list takes over at once.
        p.tap(songs, list: "All songs", id: "all", mixed: true)
        #expect(p.playing); #expect(p.queue.shuffled); #expect(p.queue.list == "all"); #expect(p.queue.next.count == 2)
    }
}
