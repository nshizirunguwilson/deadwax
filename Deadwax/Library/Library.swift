import Foundation
import Observation

/// Every song and playlist, kept in one small file on the phone.
@Observable
final class Library {
    private(set) var songs: [Song] = []
    private(set) var playlists: [Playlist] = []
    /// Clean-up suggestions you skipped.
    private(set) var skipped: Set<String> = []
    /// Goes up when a title or an artist changed, or a song came or went.
    private(set) var renamed = 0
    /// Set when the saved library could not be read or written, so the app can say so.
    var problem: String?

    private var byID: [UUID: Song] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private let file: URL

    nonisolated private struct Saved: Codable {
        var songs: [Song]
        var playlists: [Playlist]
        var skipped: Set<String>?
        /// Playlists were called crates at first. The old word stays in the file so nothing saved is lost.
        enum CodingKeys: String, CodingKey { case songs, playlists = "crates", skipped }
    }

    init(file: URL = Shelf.index) {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
            songs = saved.songs
            playlists = saved.playlists
            skipped = saved.skipped ?? []
            byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        } catch {
            // Keep the unreadable file instead of writing over it.
            let kept = file.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: kept)
            problem = "Your library list could not be read, so Deadwax started a new one. The old list was kept."
        }
    }

    // MARK: Looking things up

    func song(_ id: UUID?) -> Song? { id.flatMap { byID[$0] } }
    func songs(_ ids: [UUID]) -> [Song] { ids.compactMap { byID[$0] } }
    func playlist(_ id: UUID) -> Playlist? { playlists.first { $0.id == id } }

    /// Songs never played come last, newest first.
    func recent(_ by: Recent) -> [Song] {
        let newest = songs.sorted { $0.added > $1.added }
        func sorted(_ before: (Song, Song) -> Bool) -> [Song] {
            newest.enumerated().sorted { a, b in before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset) }.map(\.element)
        }
        return switch by {
        case .added: newest
        case .played: sorted { ($0.played ?? .distantPast) > ($1.played ?? .distantPast) }
        case .most: sorted { ($0.plays ?? 0) > ($1.plays ?? 0) }
        }
    }
    var byTitle: [Song] { songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
    var liked: [Song] { byTitle.filter(\.liked) }

    /// What a playlist holds right now, in the order it is shown.
    func songs(in playlist: Playlist, now: Date = .now) -> [Song] {
        sorted(playlist.rule.map { songs(for: $0, now: now) } ?? songs(playlist.songs), by: playlist.order ?? .own)
    }

    func songs(for rule: Rule, now: Date = .now) -> [Song] {
        let since = now.addingTimeInterval(-Double(rule.days) * 86400)
        let all: [Song] = switch rule.kind {
        case .added: recent(.added).filter { $0.added >= since }
        case .most: recent(.most).filter { ($0.plays ?? 0) > 0 }
        // A song that was never played has rested since the day it arrived. The longest rest comes first.
        case .resting: songs.filter { ($0.played ?? $0.added) < since }.sorted { ($0.played ?? $0.added) < ($1.played ?? $1.added) }
        case .never: recent(.added).filter { ($0.plays ?? 0) == 0 } // Skipping past a song is not playing it.
        case .words: search(rule.words)
        }
        return rule.limit.map { Array(all.prefix($0)) } ?? all
    }

    func sorted(_ songs: [Song], by order: Order) -> [Song] {
        func title(_ a: Song, _ b: Song) -> Bool { a.title.localizedStandardCompare(b.title) == .orderedAscending }
        return switch order {
        case .own: songs
        case .title: songs.sorted(by: title)
        case .artist: songs.sorted { a, b in
            // Songs without an artist come last.
            let x = a.artist == Song.unknownArtist, y = b.artist == Song.unknownArtist
            if x != y { return y }
            let o = a.artist.localizedStandardCompare(b.artist)
            return o == .orderedSame ? title(a, b) : o == .orderedAscending
        }
        case .length: songs.sorted { $0.duration < $1.duration }
        case .added: songs.sorted { $0.added > $1.added }
        }
    }

    var artistKeys: Set<String> { Set(songs.map { TitleTidy.key($0.artist) }) }

    func has(name: String, bytes: Int) -> Bool {
        songs.contains { $0.bytes == bytes && $0.originalName == name }
    }

    func search(_ text: String) -> [Song] {
        let words = text.lowercased().folding(options: .diacriticInsensitive, locale: nil).split(separator: " ")
        guard !words.isEmpty else { return [] }
        return byTitle.filter { s in
            let hay = "\(s.title) \(s.artist) \(s.note)".lowercased().folding(options: .diacriticInsensitive, locale: nil)
            return words.allSatisfy { hay.contains($0) }
        }
    }

    // MARK: Songs

    func add(_ song: Song) {
        songs.append(song)
        byID[song.id] = song
        renamed += 1
        save()
    }

    func update(_ id: UUID, _ change: (inout Song) -> Void) {
        guard let i = songs.firstIndex(where: { $0.id == id }) else { return }
        let old = songs[i]
        change(&songs[i])
        byID[id] = songs[i]
        if old.title != songs[i].title || old.artist != songs[i].artist { renamed += 1 }
        save()
    }

    /// Finds the silence around songs that came in before it was kept. Runs once for each song.
    func findSilence() async {
        while !Task.isCancelled {
            let some = Array(songs.filter { $0.tail == nil }.prefix(20))
            guard !some.isEmpty else { return }
            let found = await Silence.edges(of: some)
            guard !Task.isCancelled else { return }
            for i in songs.indices {
                guard let e = found[songs[i].id] else { continue }
                songs[i].head = e.head
                songs[i].tail = e.tail
                byID[songs[i].id] = songs[i]
            }
            save()
        }
    }

    func delete(_ id: UUID) {
        guard let song = byID[id] else { return }
        songs.removeAll { $0.id == id }
        byID[id] = nil
        for i in playlists.indices { playlists[i].songs.removeAll { $0 == id } }
        for url in [Shelf.music(song.file), Shelf.cover(id, small: true), Shelf.cover(id, small: false)] {
            try? FileManager.default.removeItem(at: url)
        }
        renamed += 1
        save()
    }

    // MARK: Clean-up

    /// Gives songs their better details, and returns what they had, to undo it.
    @discardableResult
    func apply(_ fixes: [Cleanup.Fix]) -> [Cleanup.Fix] {
        var old: [Cleanup.Fix] = []
        for f in fixes {
            guard let s = byID[f.song], s.title != f.title || s.artist != f.artist else { continue }
            old.append(.init(song: s.id, title: s.title, artist: s.artist))
            update(s.id) { $0.title = f.title; $0.artist = f.artist }
        }
        return old
    }

    func skip(_ finding: String, _ on: Bool = true) {
        if on { skipped.insert(finding) } else { skipped.remove(finding) }
        renamed += 1
        save()
    }

    /// Before one of two copies goes: its likes, plays and places in playlists move to the one that stays.
    func hand(over gone: UUID, to kept: UUID) {
        guard let g = byID[gone], byID[kept] != nil, gone != kept else { return }
        update(kept) {
            $0.liked = $0.liked || g.liked
            if g.plays != nil || $0.plays != nil { $0.plays = ($0.plays ?? 0) + (g.plays ?? 0) }
            $0.played = [$0.played, g.played].compactMap { $0 }.max()
            if $0.note.isEmpty { $0.note = g.note }
        }
        for i in playlists.indices {
            guard let at = playlists[i].songs.firstIndex(of: gone) else { continue }
            if playlists[i].songs.contains(kept) { playlists[i].songs.remove(at: at) } else { playlists[i].songs[at] = kept }
        }
        save()
    }

    // MARK: Playlists

    @discardableResult
    func newPlaylist(_ name: String, songs: [UUID] = [], rule: Rule? = nil) -> Playlist {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = Playlist(name: clean.isEmpty ? "New playlist" : clean, songs: songs, rule: rule)
        playlists.insert(playlist, at: 0)
        save()
        return playlist
    }

    func change(_ id: UUID, _ edit: (inout Playlist) -> Void) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        edit(&playlists[i])
        save()
    }

    /// Adds the songs that are not in it yet, and says how many that were.
    @discardableResult
    func put(_ songs: [UUID], in playlist: UUID) -> Int {
        var new = 0
        change(playlist) { for s in songs where !$0.songs.contains(s) { $0.songs.append(s); new += 1 } }
        return new
    }

    /// Moves a song in your own order so that it ends up at `index`.
    func move(_ song: UUID, to index: Int, in playlist: UUID) {
        change(playlist) {
            guard let from = $0.songs.firstIndex(of: song) else { return }
            $0.songs.remove(at: from)
            $0.songs.insert(song, at: min(max(index, 0), $0.songs.count))
        }
    }

    func like(_ ids: Set<UUID>, _ on: Bool) {
        for i in songs.indices where ids.contains(songs[i].id) {
            songs[i].liked = on
            byID[songs[i].id] = songs[i]
        }
        save()
    }

    /// Playlists you never started come last. New playlists are kept at the front, so that order is newest first.
    func playlists(by order: Stack) -> [Playlist] {
        func sorted(_ before: (Playlist, Playlist) -> Bool) -> [Playlist] {
            playlists.enumerated().sorted { a, b in before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset) }.map(\.element)
        }
        return switch order {
        case .newest: playlists
        case .name: sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .played: sorted { ($0.played ?? .distantPast) > ($1.played ?? .distantPast) }
        }
    }

    /// Playlists you put together yourself, the only ones a song can be added to.
    var handmade: [Playlist] { playlists.filter { $0.rule == nil } }

    func deletePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    // MARK: Saving

    private func save() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { saveNow() }
        }
    }

    func saveNow() {
        saving?.cancel()
        do {
            try JSONEncoder().encode(Saved(songs: songs, playlists: playlists, skipped: skipped)).write(to: file, options: .atomic)
        } catch {
            problem = "Deadwax could not save your library. Check that the iPhone has free space."
        }
    }
}
