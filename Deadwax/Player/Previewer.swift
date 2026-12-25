import AVFoundation
import Observation

/// Lets you hear a strong part of a song while you choose. Your own music waits, and nothing here counts as a play.
@Observable
final class Previewer {
    /// The song you hear now.
    private(set) var song: UUID?
    /// How long this preview lasts, in seconds.
    private(set) var lasts = 0.0
    /// A song whose file would not play.
    private(set) var failed: UUID?

    @ObservationIgnored private let player: Player
    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var returning: Task<Void, Never>?
    /// Something was previewed since your own music last played.
    @ObservationIgnored private var used = false

    private static let fadeIn = 1.0, fadeOut = 2.0, cut = 0.5

    init(player: Player) {
        self.player = player
        // Your own music starting, a call, or headphones pulled out.
        player.hushPreview = { [weak self] in self?.silence() }
    }

    func tap(_ s: Song) { song == s.id ? stop() : start(s) }

    /// The preview fades out and your own music comes back.
    func stop() {
        silence()
        comeBack(after: Self.cut)
    }

    /// Choosing is over, or the app left the screen.
    func close() {
        silence()
        failed = nil
        comeBack()
    }

    /// Fades out whatever part is playing, and nothing more.
    private func silence() {
        returning?.cancel()
        ending?.cancel()
        ending = nil
        song = nil
        guard let old = audio else { return }
        audio = nil
        old.setVolume(0, fadeDuration: Self.cut)
        Task {
            try? await Task.sleep(for: .seconds(Self.cut + 0.05))
            old.stop()
        }
    }

    /// Your own music carries on where it was. Another preview starting first calls this off.
    private func comeBack(after wait: Double = 0) {
        guard used else { return }
        returning = Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            used = false
            if player.takeBack() { return }
            // Nothing of ours to come back. Let another app's music return.
            try? await Task.sleep(for: .seconds(Self.cut + 0.2))
            guard !Task.isCancelled, !player.playing else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func start(_ s: Song) {
        silence()
        failed = nil
        let part = Highlight.part(of: s.loudness, lasting: s.duration)
        guard part.length > 0, let a = try? AVAudioPlayer(contentsOf: Shelf.music(s.file)) else { return fail(s) }
        player.lend()
        used = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        a.volume = 0
        a.currentTime = part.start
        guard a.play() else { return fail(s) }
        a.setVolume(1, fadeDuration: Self.fadeIn)
        audio = a
        lasts = part.length
        song = s.id
        let out = min(Self.fadeOut, part.length / 2)
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(part.length - out))
            guard !Task.isCancelled else { return }
            a.setVolume(0, fadeDuration: out)
            try? await Task.sleep(for: .seconds(out))
            guard !Task.isCancelled else { return }
            a.stop()
            self?.audio = nil
            self?.song = nil
            self?.comeBack()
        }
    }

    private func fail(_ s: Song) {
        Buzz.fail.play()
        failed = s.id
        comeBack(after: Self.cut)
    }
}

/// Finds the part of a song worth hearing first.
nonisolated enum Highlight {
    static let length = 20.0
    /// Intros and endings are left out.
    static let range = 0.1...0.9

    /// Loud all the way through, and best of all just after the song lifts, which is where a chorus tends to start.
    static func part(of loudness: Data, lasting duration: Double) -> (start: Double, length: Double) {
        let from = duration * range.lowerBound, to = duration * range.upperBound
        guard duration > 0, to - from > length else { return (max(0, from), max(0, to - from)) }
        guard !loudness.isEmpty else { return (from, length) }
        var sum = [0.0]
        for b in loudness { sum.append(sum.last! + Double(b)) }
        let perSecond = Double(loudness.count) / duration
        func mean(_ a: Double, _ b: Double) -> Double {
            let i = min(loudness.count - 1, max(0, Int(a * perSecond))), j = min(loudness.count, max(i + 1, Int(b * perSecond)))
            return (sum[j] - sum[i]) / Double(j - i)
        }
        var best = (start: from, score: -Double.infinity)
        for at in stride(from: from, through: to - length, by: 0.5) {
            let lift = mean(at, at + 6) - mean(at - 6, at)
            let score = mean(at, at + length) + 0.5 * max(0, lift)
            // Has to be clearly better to win over an earlier part.
            if score > best.score + 0.5 { best = (at, score) }
        }
        return (best.start, length)
    }
}
