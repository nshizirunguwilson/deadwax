import Foundation

/// How one song hands over to the next: when, and over how many seconds they overlap.
nonisolated struct Seam: Equatable {
    static let overlap = 4.0

    /// The time in the song when the next one starts.
    var at: Double
    /// Zero is a clean change.
    var blend = 0.0

    /// Nil plays the file to its very end.
    static func after(_ song: Song, next: Song?, skips: Bool, blends: Bool) -> Seam? {
        guard skips || blends else { return nil }
        let tail = song.tail ?? song.duration
        guard blends, let next, !runsInto(song, next) else { return Seam(at: tail) }
        // Short songs overlap less, so most of each is heard alone.
        let length = [overlap, song.sounding / 4, next.sounding / 4].min()!
        return length < 0.5 ? Seam(at: tail) : Seam(at: tail - length, blend: length)
    }

    /// Two songs of one artist that go on without a breath, as on a live album. Those were joined on purpose.
    static func runsInto(_ a: Song, _ b: Song) -> Bool {
        guard a.artist == b.artist, a.artist != Song.unknownArtist, let tail = a.tail, let head = b.head,
              let last = a.loudness.last, let first = b.loudness.first else { return false }
        return a.duration - tail < 0.05 && head < 0.05 && last > 90 && first > 90
    }

    /// Volumes at a point in the blend, from 0 to 1. Together they stay equally loud all the way.
    static func volumes(_ part: Double) -> (old: Float, new: Float) {
        let x = min(1, max(0, part)) * .pi / 2
        return (Float(cos(x)), Float(sin(x)))
    }
}
