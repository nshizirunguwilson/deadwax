import Foundation

/// The order of songs: what played, what is playing, what comes next.
/// A plain value with no audio in it, so every rule can be tested.
nonisolated struct PlayQueue: Codable, Equatable, Sendable {
    /// One place in the queue. The same song can be queued twice.
    struct Slot: Identifiable, Codable, Hashable, Sendable {
        var id = UUID()
        var song: UUID
        /// You put it here yourself. Otherwise it comes from the list that is playing.
        var queued = false
    }

    enum Repeat: String, Codable, Sendable { case off, all, one }

    private(set) var played: [Slot] = []
    private(set) var current: Slot?
    /// Songs you queued always come first, then the rest of the list that is playing.
    private(set) var next: [Slot] = []
    /// The list that is playing, such as a playlist's name.
    private(set) var source: String?
    /// Which list that is, as names can be the same or change. Nil for lists without a page, such as Recent.
    private(set) var list: String?
    /// How many of `next` you queued yourself.
    var queued: Int { next.prefix { $0.queued }.count }
    private(set) var shuffled = false
    var repeating = Repeat.off

    /// Order of `next` before it was shuffled.
    private var plain: [UUID] = []
    /// What `next` looked like before the last remove or clear.
    private(set) var undoable: [Slot]?

    // MARK: Starting

    /// Plays a list from one of its songs. Songs before it count as played, so Previous works.
    /// Songs you queued yourself stay, and play before the rest of the new list.
    mutating func start(_ songs: [UUID], at index: Int = 0, from source: String? = nil, list: String? = nil) {
        guard songs.indices.contains(index) else { return }
        let slots = songs.map { Slot(song: $0) }
        played = Array(slots[..<index])
        current = slots[index]
        let kept = next.prefix(queued)
        var rest = Array(slots[(index + 1)...])
        self.source = source
        self.list = list
        plain = []
        undoable = nil
        if shuffled {
            // Shuffle covers the whole list, not only what came after.
            rest = played + rest
            played = []
            plain = rest.map(\.id)
            rest.shuffle()
        }
        next = kept + rest
    }

    mutating func startShuffled(_ songs: [UUID], from source: String? = nil, list: String? = nil) {
        guard !songs.isEmpty else { return }
        shuffled = true
        start(songs, at: Int.random(in: songs.indices), from: source, list: list)
    }

    // MARK: Moving along

    /// The song ended by itself.
    mutating func finish() -> Bool {
        if repeating == .one, current != nil { return true }
        return skip()
    }

    /// Goes to the next song. False when there is nothing left.
    mutating func skip() -> Bool {
        if next.isEmpty {
            guard repeating != .off, let current else { return false }
            // The list comes round again. Songs you queued were for once.
            let all = played + [current], list = all.filter { !$0.queued }
            next = (list.isEmpty ? all : list).map { Slot(song: $0.song) }
            played = []
            self.current = nil
            if shuffled { next.shuffle() }
        }
        if let current { played.append(current) }
        current = next.removeFirst()
        undoable = nil
        return true
    }

    mutating func back() -> Bool {
        guard let last = played.popLast() else { return false }
        if let current { next.insert(current, at: current.queued ? 0 : queued) }
        current = last
        undoable = nil
        return true
    }

    /// Plays a song from further down now. Songs before it in the same part count as played,
    /// so picking from the list leaves the songs you queued waiting.
    mutating func jump(to id: UUID) {
        guard let i = next.firstIndex(where: { $0.id == id }) else { return }
        if let current { played.append(current) }
        let first = next[i].queued ? 0 : queued
        played += next[first..<i]
        current = next[i]
        next.removeSubrange(first...i)
        undoable = nil
    }

    // MARK: Arranging

    /// Puts a song in an exact gap: 0 is right after the current song.
    /// Up to the end of your own songs it joins them. Further down it joins the list.
    mutating func place(_ song: UUID, at gap: Int) {
        let slot = Slot(song: song, queued: gap <= queued)
        guard current != nil else { current = slot; return }
        next.insert(slot, at: min(max(gap, 0), next.count))
        undoable = nil
    }

    mutating func playNext(_ songs: [UUID]) {
        for song in songs.reversed() { place(song, at: 0) }
    }

    /// Plays a song at once and leaves everything that was coming after it.
    mutating func playNow(_ song: UUID) {
        if let current { played.append(current) }
        current = Slot(song: song)
        undoable = nil
    }

    /// Adds songs after the ones you queued before, ahead of the rest of the list.
    mutating func enqueue(_ songs: [UUID]) {
        for song in songs { place(song, at: queued) }
    }

    /// Moves a slot so that it ends up at `index`, among your own songs or in the list.
    mutating func move(_ id: UUID, to index: Int, queued own: Bool) {
        guard let from = next.firstIndex(where: { $0.id == id }) else { return }
        var slot = next.remove(at: from)
        slot.queued = own
        next.insert(slot, at: own ? min(max(index, 0), queued) : min(max(index, queued), next.count))
        undoable = nil
    }

    mutating func remove(_ id: UUID) {
        guard next.contains(where: { $0.id == id }) else { return }
        undoable = next
        next.removeAll { $0.id == id }
    }

    /// Takes out the songs you queued. The list that is playing goes on.
    mutating func clear() {
        guard queued > 0 else { return }
        undoable = next
        next.removeFirst(queued)
    }

    mutating func undo() {
        guard let undoable else { return }
        next = undoable
        self.undoable = nil
    }

    mutating func setShuffled(_ on: Bool) {
        guard on != shuffled else { return }
        shuffled = on
        undoable = nil
        // Only the list is shuffled. Your own songs keep the order you gave them.
        let own = next.prefix(queued)
        let rest = next.dropFirst(queued)
        if on {
            plain = rest.map(\.id)
            next = own + rest.shuffled()
        } else {
            // Back to the first order. Songs placed in it meanwhile come first.
            let place = Dictionary(plain.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            let added = rest.filter { place[$0.id] == nil }
            next = own + added + rest.filter { place[$0.id] != nil }.sorted { place[$0.id]! < place[$1.id]! }
            plain = []
        }
    }

    /// Forgets a song that was deleted. True when it was the one playing.
    mutating func forget(_ keep: (UUID) -> Bool) -> Bool {
        played.removeAll { !keep($0.song) }
        next.removeAll { !keep($0.song) }
        undoable = nil
        if let current, !keep(current.song) {
            self.current = next.isEmpty ? nil : next.removeFirst()
            return true
        }
        return false
    }
}

extension PlayQueue.Slot {
    /// Queues saved before songs were marked as queued still open.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), song: try c.decode(UUID.self, forKey: .song),
                  queued: try c.decodeIfPresent(Bool.self, forKey: .queued) ?? false)
    }
}
