import Foundation
import Testing
@testable import Deadwax

struct PlaylistTests {
    private let now = Date(timeIntervalSince1970: 10_000_000)
    private func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86400) }
    private func shelf(_ songs: [Song]) -> Library {
        let l = Library(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
        songs.forEach(l.add)
        return l
    }
    private func song(_ t: String, by artist: String = "A", long: Double = 60, added: Double = 0, played: Double? = nil, plays: Int? = nil) -> Song {
        Song(file: t, originalName: t, bytes: 1, title: t, artist: artist, duration: long, added: days(added), loudness: Data(), played: played.map(days), plays: plays)
    }
    private func titles(_ l: Library, _ r: Rule) -> [String] { l.songs(for: r, now: now).map(\.title) }

    @Test func movesBothWaysAndStaysInBounds() {
        let s = ["a", "b", "c", "d"].map { song($0) }, l = shelf(s), p = l.newPlaylist("P", songs: s.map(\.id)).id
        func order() -> String { l.songs(l.playlist(p)!.songs).map(\.title).joined() }
        l.move(s[0].id, to: 2, in: p); #expect(order() == "bcad")
        l.move(s[3].id, to: 0, in: p); #expect(order() == "dbca")
        l.move(s[3].id, to: 99, in: p); #expect(order() == "bcad")
        l.move(UUID(), to: 0, in: p); #expect(order() == "bcad")
    }
    @Test func sortingKeepsYourOwnOrder() {
        let s = [song("Song 10", by: "Zuba", long: 30, added: 3), song("song 2", by: Song.unknownArtist, long: 90, added: 1), song("Alpha", by: "abba", long: 60, added: 2)]
        let l = shelf(s), p = l.newPlaylist("P", songs: s.map(\.id)).id
        func shown(_ o: Order) -> [String] { l.change(p) { $0.order = o }; return l.songs(in: l.playlist(p)!).map(\.title) }
        #expect(shown(.title) == ["Alpha", "song 2", "Song 10"])
        #expect(shown(.artist) == ["Alpha", "Song 10", "song 2"])
        #expect(shown(.length) == ["Song 10", "Alpha", "song 2"])
        #expect(shown(.added) == ["song 2", "Alpha", "Song 10"])
        #expect(shown(.own) == ["Song 10", "song 2", "Alpha"])
    }
    @Test func rulesPickTheRightSongs() {
        let l = shelf([song("new", added: 2), song("old", added: 60), song("rested", added: 80, played: 40, plays: 3), song("fresh", added: 80, played: 1, plays: 9)])
        #expect(titles(l, Rule(kind: .added, days: 7)) == ["new"])
        #expect(titles(l, Rule(kind: .most)) == ["fresh", "rested"])
        #expect(titles(l, Rule(kind: .resting, days: 30)) == ["old", "rested"])
        #expect(titles(l, Rule(kind: .never)) == ["new", "old"])
        #expect(titles(l, Rule(kind: .most, limit: 1)) == ["fresh"])
    }
    @Test func wordsFindEverySpelling() {
        let l = shelf([song("a", by: "Papi Clever & Dorcas"), song("b", by: "PAPI CLEVER & DORCAS Ft X"), song("Papi Clever medley", by: Song.unknownArtist), song("c", by: "Other")])
        #expect(titles(l, Rule(kind: .words, words: "papi clever")) == ["a", "b", "Papi Clever medley"])
        #expect(titles(l, Rule(kind: .words, words: "  ")).isEmpty)
    }
    @Test func putCountsOnlyNewSongs() {
        let s = [song("a"), song("b")], l = shelf(s), p = l.newPlaylist("P", songs: [s[0].id]).id
        #expect(l.put(s.map(\.id), in: p) == 1); #expect(l.playlist(p)?.songs == s.map(\.id))
        l.newPlaylist("R", rule: Rule()); #expect(l.handmade.map(\.name) == ["P"])
    }
    @Test func oldPlaylistsOpenAndRulesSurviveSaving() throws {
        let old = try JSONDecoder().decode(Playlist.self, from: Data(#"{"id":"0024F6CF-C5CB-49E9-AFF4-FB120F7CA86B","name":"Running","songs":[]}"#.utf8))
        #expect(old.order == nil); #expect(old.rule == nil)
        let p = Playlist(name: "x", order: .artist, rule: Rule(kind: .words, words: "q", limit: nil))
        #expect(try JSONDecoder().decode(Playlist.self, from: JSONEncoder().encode(p)) == p)
    }
    @Test func playlistsSortThreeWays() {
        let l = shelf([]); let a = l.newPlaylist("Walk").id, b = l.newPlaylist("calm").id; l.newPlaylist("Run")
        func names(_ o: Stack) -> [String] { l.playlists(by: o).map(\.name) }
        #expect(names(.newest) == ["Run", "calm", "Walk"]); #expect(names(.name) == ["calm", "Run", "Walk"])
        #expect(names(.played) == names(.newest))
        l.change(a) { $0.played = days(1) }; l.change(b) { $0.played = days(2) }
        #expect(names(.played) == ["Walk", "calm", "Run"])
    }
}
