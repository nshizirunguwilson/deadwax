import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Plays the queue and keeps the lock screen up to date.
@Observable
final class Player {
    enum Sleep: Equatable { case off, at(Date), endOfSong }

    private(set) var queue = PlayQueue() { didSet { if queue != oldValue { remember() } } }
    private(set) var playing = false
    private(set) var time = 0.0
    private(set) var sleep = Sleep.off
    /// Which way the last change of song went, so the screen can move the same way.
    private(set) var forward = true
    var problem: String?
    /// What happens between songs.
    var skipsSilence: Bool { didSet { settings.set(skipsSilence, forKey: "skipsSilence"); tick() } }
    var blends: Bool { didSet { settings.set(blends, forKey: "blends"); tick() } }
    /// Quiets a song preview whenever the player starts or is told to stop.
    @ObservationIgnored var hushPreview: () -> Void = {}

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private let session: URL
    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var loaded: UUID?
    @ObservationIgnored private let ender = Ender()
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var watchers: [Task<Void, Never>] = []
    @ObservationIgnored private var resumeAfterCall = false
    /// The queue places already marked as played, and as really listened to.
    @ObservationIgnored private var started: UUID?
    @ObservationIgnored private var heard: UUID?
    /// The beat of one song, and the work that reads it.
    @ObservationIgnored private var beat: (song: UUID, beat: Beat?)?
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// The music is waiting for previews to end, and the fade that got it there.
    @ObservationIgnored private var lent = false
    @ObservationIgnored private var lending: Task<Void, Never>?

    /// The song before, still fading out under the one that is playing.
    @ObservationIgnored private(set) var leaving: AVAudioPlayer?
    @ObservationIgnored private var blending: Task<Void, Never>?
    /// You moved into the silence at the end yourself, so it plays.
    @ObservationIgnored private var pastTail = false

    nonisolated private struct Session: Codable { var queue: PlayQueue; var time: Double }

    init(library: Library, session: URL = Shelf.session, settings: UserDefaults = .standard) {
        self.library = library
        self.session = session
        self.settings = settings
        skipsSilence = settings.object(forKey: "skipsSilence") as? Bool ?? true
        blends = settings.bool(forKey: "blends")
        ender.done = { [weak self] which in
            // A song that already handed over has nothing left to say.
            guard let self, let audio, ObjectIdentifier(audio) == which else { return }
            songEnded()
        }
        if let data = try? Data(contentsOf: session), let saved = try? JSONDecoder().decode(Session.self, from: data) {
            // Time first: setting the queue saves both, and must not save a zero over the real place.
            var q = saved.queue
            let gone = q.forget { library.song($0) != nil }
            if !gone, let song = library.song(q.current?.song) { time = min(saved.time, max(0, song.duration - 1)) }
            queue = q
        }
        setUpRemote()
        watch()
    }

    var song: Song? { library.song(queue.current?.song) }
    var duration: Double { song?.duration ?? 0 }
    /// Where the song starts when nobody chose a place.
    private var head: Double { skipsSilence || blends ? song?.head ?? 0 : 0 }

    /// How high the five bars are right now, from 0 to 1. Nil while the beat is still being read.
    var levels: [Double]? {
        guard let audio, let beat, beat.song == song?.id, let curves = beat.beat else { return nil }
        // Headphones play a little late. Wait for the ear.
        return curves.levels(at: audio.currentTime - AVAudioSession.sharedInstance().outputLatency)
    }

    // MARK: Controls

    func play(_ songs: [Song], from song: Song? = nil, list: String, id: String? = nil) {
        guard !songs.isEmpty else { return }
        forward = true
        queue.start(songs.map(\.id), at: song.flatMap { s in songs.firstIndex { $0.id == s.id } } ?? 0, from: list, list: id)
        stamp(id)
        begin()
    }

    /// One song on its own, from Search or Receive. The queue you arranged stays after it.
    func playNow(_ song: Song) {
        forward = true
        queue.playNow(song.id)
        begin()
    }

    func shuffle(_ songs: [Song], list: String, id: String? = nil) {
        guard !songs.isEmpty else { return }
        forward = true
        queue.startShuffled(songs.map(\.id), from: list, list: id)
        stamp(id)
        begin()
    }

    /// A tap on a playlist's disc: starts it, or pauses and resumes it when it is the one that is on.
    func tap(_ songs: [Song], list: String, id: String, mixed: Bool = false) {
        // A list that ran to its end starts over.
        let over = !playing && queue.next.isEmpty && time <= head
        if queue.list == id, song != nil, !over { return toggle() }
        if mixed || queue.shuffled { shuffle(songs, list: list, id: id) } else { play(songs, list: list, id: id) }
    }

    /// Remembers when a playlist was last started.
    private func stamp(_ list: String?) {
        if let id = list.flatMap(UUID.init) { library.change(id) { $0.played = Date() } }
    }

    func toggle() { playing ? pause() : resume() }

    func resume() { resume(over: 0) }

    /// Starts the sound. Over some seconds when it rises out of the song before.
    private func resume(over blend: Double) {
        guard song != nil else { return }
        hushPreview()
        lending?.cancel()
        let softly = lent
        lent = false
        if loaded != queue.current?.id { load(at: time) }
        guard let audio else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            problem = "iOS would not start the sound. Another app may be using it."
            return
        }
        audio.volume = softly || blend > 0 ? 0 : 1
        playing = audio.play()
        if softly { audio.setVolume(1, fadeDuration: 0.8) }
        if blend > 0 { cross(over: blend) }
        if playing { listen() }
        if playing, started != loaded, let song {
            started = loaded
            library.update(song.id) { $0.played = Date() }
        }
        tick()
        showOnLockScreen()
    }

    func pause() {
        hushPreview()
        lent = false
        letGo()
        audio?.pause()
        if let audio { time = audio.currentTime }
        playing = false
        ticking?.cancel()
        remember()
        showOnLockScreen()
    }

    /// Fades out and waits at the same spot while a song is previewed.
    func lend() {
        guard playing, let audio else { return }
        letGo()
        let spot = audio.currentTime
        audio.setVolume(0, fadeDuration: 0.4)
        lending = Task {
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled else { return }
            audio.pause()
            audio.currentTime = spot
        }
        time = spot
        playing = false
        lent = true
        ticking?.cancel()
        remember()
        showOnLockScreen()
    }

    /// The preview is over. False when no music was waiting.
    func takeBack() -> Bool {
        guard lent else { return false }
        resume()
        return playing
    }

    func skip() {
        forward = true
        if queue.skip() { begin() } else { stopAtEnd() }
    }

    func back() {
        if time > head + 3 || queue.played.isEmpty { return seek(head) }
        forward = false
        if queue.back() { begin() }
    }

    func seek(_ to: Double) {
        time = min(max(0, to), max(0, duration - 0.2))
        audio?.currentTime = time
        pastTail = time >= song?.tail ?? .infinity
        tick()
        showOnLockScreen()
    }

    func jump(to slot: UUID) {
        forward = true
        queue.jump(to: slot)
        begin()
    }

    /// Changes the order of the queue without touching the sound, unless nothing was playing yet.
    func arrange(_ change: (inout PlayQueue) -> Void) {
        let was = queue.current?.id
        change(&queue)
        if queue.current?.id != was { begin() } else { showOnLockScreen() }
    }

    func delete(_ song: Song) {
        let wasPlaying = playing
        if queue.current?.song == song.id { letGo(); audio?.stop(); audio = nil; loaded = nil }
        library.delete(song.id)
        if queue.forget({ library.song($0) != nil }) {
            time = 0
            remember()
            playing = false
            if wasPlaying, queue.current != nil { begin() } else { showOnLockScreen() }
        }
    }

    func setSleep(_ value: Sleep) {
        sleep = value
        tick()
    }

    // MARK: Inside

    private func begin(over blend: Double = 0) {
        if blend == 0 { letGo() }
        time = 0
        loaded = nil
        started = nil
        heard = nil
        var tries = 0
        while queue.current != nil, tries < 20 {
            load(at: 0)
            if audio != nil { return resume(over: blend) }
            tries += 1
            if !queue.skip() { break }
        }
        stopAtEnd()
    }

    private func load(at start: Double) {
        audio?.stop()
        audio = nil
        loaded = nil
        guard let song else { return }
        do {
            let a = try AVAudioPlayer(contentsOf: Shelf.music(song.file))
            a.delegate = ender
            a.prepareToPlay()
            time = start > 0 ? start : head
            a.currentTime = time
            pastTail = time >= song.tail ?? .infinity
            audio = a
            loaded = queue.current?.id
            // The queue was saved with the place in the song before.
            remember()
        } catch {
            problem = "\u{201C}\(song.title)\u{201D} could not be played. Try sending it again."
        }
    }

    /// How this song hands over, as things stand now.
    private var seam: Seam? {
        guard !pastTail, let song else { return nil }
        let alone = sleep == .endOfSong || queue.repeating == .one
        // When the list comes round again, the first song is as good a guess as any.
        let next = library.song(queue.next.first?.song ?? (queue.repeating == .all ? queue.played.first?.song : nil))
        return Seam.after(song, next: alone ? nil : next, skips: skipsSilence, blends: blends)
    }

    /// The song reached its seam.
    private func handOver(_ seam: Seam) {
        // Jumping close to the end leaves less room to blend.
        let left = seam.at + seam.blend - time
        guard seam.blend > 0, left > 0.5, let old = audio else { return songEnded() }
        letGo()
        old.delegate = nil
        leaving = old
        audio = nil
        forward = true
        if queue.finish() { begin(over: left) } else { stopAtEnd() }
    }

    /// Turns the song before down while this one comes up.
    private func cross(over length: Double) {
        guard let old = leaving, let new = audio else { return }
        blending = Task { [weak self] in
            let step = 0.1, clock = ContinuousClock(), start = clock.now
            var part = 0.0
            while part < 1 {
                part = min(1, ((clock.now - start) / .seconds(1) + step) / length)
                let v = Seam.volumes(part)
                old.setVolume(v.old, fadeDuration: step)
                new.setVolume(v.new, fadeDuration: step)
                try? await Task.sleep(for: .seconds(step))
                guard !Task.isCancelled else { return }
            }
            old.stop()
            self?.leaving = nil
        }
    }

    /// The song before goes quiet quickly, and this one is itself again.
    private func letGo() {
        blending?.cancel()
        blending = nil
        guard let old = leaving else { return }
        leaving = nil
        old.setVolume(0, fadeDuration: 0.2)
        audio?.volume = 1
        Task {
            try? await Task.sleep(for: .seconds(0.25))
            old.stop()
        }
    }

    private func songEnded() {
        if sleep == .endOfSong {
            sleep = .off
            if queue.skip() { time = 0; loaded = nil; load(at: 0) } else { audio?.stop(); time = head; audio?.currentTime = head; pastTail = false; remember() }
            playing = false
            ticking?.cancel()
            return showOnLockScreen()
        }
        forward = true
        if queue.finish() { begin() } else { stopAtEnd() }
    }

    private func stopAtEnd() {
        letGo()
        audio?.stop()
        audio?.currentTime = head
        time = head
        pastTail = false
        remember()
        playing = false
        ticking?.cancel()
        showOnLockScreen()
    }

    private func tick() {
        ticking?.cancel()
        guard playing || sleep != .off else { return }
        ticking = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                // Wakes up right on the seam when it is near.
                var wait = 0.25
                if let self, playing, let audio, let seam { wait = min(wait, max(0.01, seam.at - audio.currentTime)) }
                try? await Task.sleep(for: .seconds(wait), tolerance: .milliseconds(5))
                guard let self, !Task.isCancelled else { return }
                if playing, let audio, audio.isPlaying {
                    time = audio.currentTime
                    countPlay()
                    if let seam, time >= seam.at { return handOver(seam) }
                }
                if case .at(let end) = sleep, Date() >= end { sleep = .off; pause(); return }
                n += 1
                if n % 40 == 0 { remember() }
            }
        }
    }

    /// Reads the beat of the song that is playing, once.
    private func listen() {
        guard let song, beat?.song != song.id else { return }
        listening?.cancel()
        beat = (song.id, nil)
        let id = song.id, url = Shelf.music(song.file)
        let work = Task.detached(priority: .utility) { Beat.read(url) }
        listening = Task { [weak self] in
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled, let self, beat?.song == id { beat = (id, found) }
        }
    }

    /// Half a minute, or half of a short song, counts as a play. Skipping past does not.
    private func countPlay() {
        guard heard != loaded, let song, time - head >= min(30, song.sounding / 2) else { return }
        heard = loaded
        library.update(song.id) { $0.plays = ($0.plays ?? 0) + 1 }
    }

    func remember() {
        if let data = try? JSONEncoder().encode(Session(queue: queue, time: time)) {
            try? data.write(to: session, options: .atomic)
        }
    }

    // MARK: Lock screen, headphones, calls

    private func setUpRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.skip(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.back(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(e.positionTime)
            return .success
        }
    }

    private func watch() {
        let center = NotificationCenter.default
        watchers.append(Task { [weak self] in
            let calls = center.notifications(named: AVAudioSession.interruptionNotification).map { note -> (UInt, UInt) in
                (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0, note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            }
            for await (type, options) in calls {
                guard let self else { return }
                if type == AVAudioSession.InterruptionType.began.rawValue {
                    resumeAfterCall = playing
                    pause()
                } else if resumeAfterCall, AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) {
                    resumeAfterCall = false
                    resume()
                }
            }
        })
        watchers.append(Task { [weak self] in
            let routes = center.notifications(named: AVAudioSession.routeChangeNotification).map {
                $0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            }
            // Headphones pulled out: stop, do not blast the speaker.
            for await reason in routes where reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                self?.pause()
            }
        })
    }

    private func showOnLockScreen() {
        let center = MPNowPlayingInfoCenter.default()
        guard let song else { center.nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyPlaybackDuration: song.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if let art = Self.lockScreenArt(Shelf.cover(song.id, small: false)) { info[MPMediaItemPropertyArtwork] = art }
        center.nowPlayingInfo = info
        MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = true
    }

    /// Outside the main actor on purpose: iOS asks for the picture from its own thread.
    nonisolated private static func lockScreenArt(_ url: URL) -> MPMediaItemArtwork? {
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}

private final class Ender: NSObject, AVAudioPlayerDelegate {
    var done: (ObjectIdentifier) -> Void = { _ in }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let which = ObjectIdentifier(player)
        Task { @MainActor in self.done(which) }
    }
}
