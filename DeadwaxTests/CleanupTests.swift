import Foundation
import Testing
@testable import Deadwax

struct CleanupTests {
    private func song(_ title: String, _ artist: String = Song.unknownArtist, file: String = "x.mp3", long: Double = 200) -> Song {
        Song(file: file, originalName: file, bytes: 1, title: title, artist: artist, duration: long, loudness: Data())
    }
    private func only(_ songs: [Song], _ kind: Cleanup.Kind) -> [Cleanup.Finding] { Cleanup.look(at: songs).filter { $0.kind == kind } }

    @Test func leavesTidySongsAlone() {
        #expect(Cleanup.look(at: [song("Fix You", "Coldplay"), song("Yellow", "Coldplay"), song("Only you", "Ben Kayiranga feat. The Ben"),
                                  song("Uru Rukundo", "Daniel NGARUKIYE cover by Phoibe"), song("EDENi", "Chriss Eazy"), song("Time", "MTC"),
                                  song("Hold on by Kay feat. The Ben", "Kay(BENIWE)")]).isEmpty)
    }
    @Test func readsArtistFromTitleOrFile() {
        func fix(_ s: Song) -> [String] { only([s], .missing).flatMap { $0.fixes.flatMap { [$0.title, $0.artist] } } }
        #expect(fix(song("This World Is Not My Home-Jim Reeves")) == ["This World Is Not My Home", "Jim Reeves"])
        #expect(fix(song("Nimekupata Yesu, Ambassadors of Christ Choir Album 11, 2015 (+250780000000)")) == ["Nimekupata Yesu", "Ambassadors of Christ Choir"])
        #expect(fix(song("URUKUNDO-LYRICS, AMBASSADORS OF CHRIST CHOIR 2019 Copyright Reserved")) == ["Urukundo", "Ambassadors of Christ Choir"])
        #expect(fix(song("Sleeping At Last", file: "Sleeping At Last - _Saturn_ (Official Music Video).mp3")) == ["Saturn", "Sleeping At Last"])
        #expect(fix(song("Tuzatsinda", file: "_TUZATSINDA_ -  RWANDA All Stars.mp3")) == ["Tuzatsinda", "RWANDA All Stars"])
        #expect(fix(song("Alexis DUSABE", file: "Alexis DUSABE _ Mfite Umukunzi.mp3")) == ["Mfite Umukunzi", "Alexis DUSABE"])
        #expect(only([song("Phil emon", file: "Phil emon_RING (Audio).mp3")], .missing).map(\.ready) == [false])
    }
    @Test func turnsSwappedOnesRound() {
        func fix(_ s: Song, _ rest: [Song] = []) -> [String] { only([s] + rest, .swapped).flatMap { $0.fixes.flatMap { [$0.title, $0.artist] } } }
        #expect(fix(song("Lana Del Rey", "Art Deco"), [song("Sad Girl", "Lana Del Rey")]) == ["Art Deco", "Lana Del Rey"])
        #expect(fix(song("Selena Gomez (Slowed + Reverb)", "Love You Like A Love Song")) == ["Love You Like A Love Song (Slowed + Reverb)", "Selena Gomez"])
        #expect(fix(song("Hillsong UNITED - Live in Israel", "Oceans (Where Feet May Fail)")) == ["Oceans (Where Feet May Fail) - Live in Israel", "Hillsong UNITED"])
        #expect(fix(song("LYRICS - PAPI CLEVER & DORCAS ft MERCI PIANIST", "Betelehemu (164 G)"), [song("Narakwiboneye", "Papi Clever & Dorcas")])
                == ["Betelehemu (164 G) (feat. Merci Pianist)", "Papi Clever & Dorcas"])
    }
    @Test func bringsSpellingsTogether() throws {
        let a = song("One", "Camila Cabello"), b = song("Two", "Camilacabello"), c = song("Three", "PAPI & DORCAS ft MERCI"), d = song("Four", "Papi & Dorcas")
        let all = only([a, b, c, d], .spelling)
        #expect(all.count == 2)
        let camila = try #require(all.first { $0.names.contains("Camilacabello") })
        #expect(camila.names == ["Camila Cabello", "Camilacabello"]); #expect(Set(camila.fixes.map(\.song)) == [a.id, b.id])
        #expect(camila.written("Camilacabello").allSatisfy { $0.artist == "Camilacabello" })
        let papi = try #require(all.first { $0.names == ["Papi & Dorcas"] })
        #expect(papi.fixes == [.init(song: c.id, title: "Three (feat. Merci)", artist: "Papi & Dorcas")])
    }
    @Test func keepsWhatFollowsAGuest() {
        let all = only([song("Tugiye", "PAPI ft MERCI PIANIST : MORNING WORSHIP 148"), song("Two", "Papi")], .spelling)
        #expect(all.first?.fixes.first?.title == "Tugiye (feat. Merci Pianist) - Morning Worship 148")
    }
    @Test func cleansTitles() {
        #expect(only([song("IMIGAMBI YAWE-Nice Ndatabaye", "Nice Ndatabaye")], .title).first?.fixes.first?.title == "Imigambi Yawe")
        #expect(Cleanup.tidyTitle("Bandana (Choir Version) (2)") == "Bandana (Choir Version)")
        for t in ["Lyrics", "Fendi 2", "Summer (2012)", "Imyaka 3 Remix (Studio session)"] { #expect(Cleanup.tidyTitle(t) == t) }
    }
    @Test func findsDoublesButNotRemixes() {
        let a = song("Maze of Mirrors", "Gordy Laom", long: 237), b = song("Maze of Mirrors", "Gordy Laom", long: 276)
        let all = only([a, b, song("Broken", "N"), song("Broken (Qweenzy Remix)", "N")], .double)
        #expect(all.map { $0.fixes.map(\.song) } == [[b.id, a.id]])
        #expect(Cleanup.look(at: [a, b], skipped: Set(all.map(\.id))).isEmpty)
    }
    @Test func appliesUndoesAndRemembersSkips() {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let l = Library(file: f), s = song("Lana Del Rey", "Art Deco"); l.add(s)
        let old = l.apply([.init(song: s.id, title: "Art Deco", artist: "Lana Del Rey")])
        #expect(l.song(s.id)?.title == "Art Deco"); l.apply(old); #expect(l.song(s.id) == s)
        l.skip("x"); l.skip("y"); l.skip("y", false); l.saveNow()
        #expect(Library(file: f).skipped == ["x"])
    }
    @Test func skippingPastIsNotPlaying() {
        let l = Library(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
        var skipped = song("Skipped", "N"), heard = song("Heard", "N")
        skipped.played = Date(); heard.played = Date(); heard.plays = 1
        [skipped, heard].forEach(l.add)
        #expect(l.songs(for: Rule(kind: .never)).map(\.id) == [skipped.id])
    }
    @Test func theCopyThatStaysTakesOver() {
        let l = Library(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
        var a = song("A", "N"); a.liked = true; a.plays = 3
        let b = song("A", "N"), c = song("C", "N"); [a, b, c].forEach(l.add)
        let p = l.newPlaylist("P", songs: [c.id, a.id]).id, q = l.newPlaylist("Q", songs: [a.id, b.id]).id
        l.hand(over: a.id, to: b.id); l.delete(a.id)
        #expect(l.playlist(p)?.songs == [c.id, b.id]); #expect(l.playlist(q)?.songs == [b.id])
        #expect(l.song(b.id)?.liked == true); #expect(l.song(b.id)?.plays == 3)
    }
}
