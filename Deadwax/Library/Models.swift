import Foundation

nonisolated struct Song: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    /// Name of the audio file inside the app's Music folder.
    var file: String
    /// Name the file had on the Mac.
    var originalName: String
    var bytes: Int
    var title: String
    var artist: String
    var duration: Double
    var added = Date()
    /// Loudness from start to end, 600 steps, 0 to 255.
    var loudness: Data
    var liked = false
    var note = ""
    /// When it last started playing. Empty for songs saved before this was kept.
    var played: Date?
    /// How often it was really listened to.
    var plays: Int?
    /// The first and last moment of sound, in seconds. Empty until the song was listened through.
    var head: Double?
    var tail: Double?

    /// How long there is something to hear.
    var sounding: Double { max(0, (tail ?? duration) - (head ?? 0)) }

    static let unknownArtist = "Unknown artist"
}

/// The ways to sort Recent on Home.
nonisolated enum Recent: String, CaseIterable, Sendable {
    case played = "Recently played", added = "Recently added", most = "Most played"
}

/// The ways to sort a playlist. Sorting only changes what you see: your own order is kept.
nonisolated enum Order: String, Codable, CaseIterable, Sendable {
    case own, title, artist, length, added

    var name: String {
        switch self {
        case .own: "My order"
        case .title: "Title"
        case .artist: "Artist"
        case .length: "Shortest first"
        case .added: "Newest first"
        }
    }
}

/// What goes into a playlist that fills itself.
nonisolated struct Rule: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case added, most, resting, never, words }
    var kind = Kind.added
    /// How far back to look, for `added` and `resting`.
    var days = 30
    /// What to look for, for `words`.
    var words = ""
    /// The most songs it may hold. Nil is no limit.
    var limit: Int? = 50

    var name: String {
        switch kind {
        case .added: "Added in the last \(Rule.span(days))"
        case .most: "Most played"
        case .resting: "Not played in \(days == 90 ? "" : "a ")\(Rule.span(days))"
        case .never: "Never played"
        case .words: words.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static let spans = [7, 30, 90]
    static func span(_ days: Int) -> String { days == 7 ? "week" : days == 30 ? "month" : "3 months" }
}

nonisolated struct Playlist: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var songs: [UUID] = []
    /// Nil is your own order. Playlists saved before sorting existed have none.
    var order: Order?
    /// Set when the playlist fills itself. Its `songs` stay empty.
    var rule: Rule?
    /// When you last started it. Empty for playlists saved before this was kept.
    var played: Date?
}

/// The ways to sort your playlists.
nonisolated enum Stack: String, CaseIterable, Sendable {
    case played = "Recently played", name = "Name", newest = "Newest"
}

nonisolated enum Clock {
    /// 4:30, or 1:02:09 past an hour.
    static func short(_ seconds: Double) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 36 min, or 1 hr 20 min.
    static func long(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60) min"
    }

    static func count(_ n: Int) -> String { n == 1 ? "1 song" : "\(n) songs" }
}
