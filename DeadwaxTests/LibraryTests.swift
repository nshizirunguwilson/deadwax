import Foundation
import Testing
import UIKit
@testable import Deadwax

struct LibraryTests {
    @Test(arguments: [
        ("@coldplay - Fix You (Lyrics).mp3", "Fix You", "Coldplay"),
        ("Zuba Ray - Basara (Official Music Video).mp3", "Basara", "Zuba Ray"),
        ("Lana Del Rey - Cinnamon Girl [Official Audio].mp3", "Cinnamon Girl", "Lana Del Rey"),
        ("BUTERA KNOWLESS - INSHURO 1000 (Official Video 2016).mp3", "Inshuro 1000", "Butera Knowless"),
        ("Atlantis.m4a", "Atlantis", nil),
        ("6ix9ine - Bori.mp3", "Bori", "6ix9ine"),
        ("Alexis DUSABE __ Mfite Umukunzi (Official Video ).mp3", "Mfite Umukunzi", "Alexis DUSABE"),
        ("NAMENYE NEZA - HOLY NATION Choir _ADEPR GATENGA (Official Video).mp3", "Namenye Neza", "HOLY NATION Choir"),
        ("I Surrender - Hillsong Worship.mp3", "I Surrender", "Hillsong Worship"),
        ("Interstellar Main Theme - Extra Extended - Soundtrack by  Hans Zimmer.mp3", "Interstellar Main Theme", "Hans Zimmer"),
        ("Icyo Mbarusha by Priscillah Official Video.mp3", "Icyo Mbarusha", "Priscillah"),
        ("NITWEBWE IMBARAGA BY MAJOR ROBERT #rwanda #military.mp3", "Nitwebwe Imbaraga", "Major Robert"),
        ("\u{1D47A}\u{1D486}\u{1D48D} - \u{1D47A}\u{1D486}.mp3", "Se", "Sel"),
        ("Ed Sheeran - Perfect (Official Music Video) - Ed Sheeran.mp3", "Perfect", "Ed Sheeran"),
        ("Fireboy DML - Energy (Audio) - FireboyDMLVEVO.mp3", "Energy", "Fireboy DML"),
        ("FOLA, Ayra Starr - treat u right (official video) - FolapondisVEVO.mp3", "Treat U Right", "FOLA, Ayra Starr"),
        ("Iby'Imana ikora 45 Agakiza - Papi Clever & Dorcas - Video lyrics (2021) - PaPi Clever & Dorcas.mp3", "Iby'Imana ikora 45 Agakiza", "Papi Clever & Dorcas"),
        ("Stand by Me.mp3", "Stand by Me", nil),
        ("Day by Day.mp3", "Day by Day", nil),
        ("Majeshi Makali by RDF Military Band.mp3", "Majeshi Makali", "RDF Military Band"),
    ] as [(String, String, String?)]) func tidies(file: String, title: String, artist: String?) {
        let r = TitleTidy.tidy(fileName: file)
        #expect(r.title == title); #expect(r.artist?.lowercased() == artist?.lowercased())
    }
    @Test func tagsWinOverFileName() {
        let r = TitleTidy.tidy(fileName: "track01.mp3", tagTitle: "Time", tagArtist: "Hans Zimmer - Topic")
        #expect(r == .init(title: "Time", artist: "Hans Zimmer"))
    }
    @Test func knownArtistsSettleTheOrder() {
        let r = TitleTidy.tidy(fileName: "Mbeg'urukundo 149 Gushimisha - Papi Clever & Dorcas - Video lyrics (2020).mp3", knownArtists: ["papicleverdorcas"])
        #expect(r == .init(title: "Mbeg'urukundo 149 Gushimisha", artist: "Papi Clever & Dorcas"))
    }
    @Test func neverEmpty() {
        for n in ["Official Video.mp3", "(Lyrics).mp3", "-.mp3", "4K.mp3"] { #expect(!TitleTidy.tidy(fileName: n).title.isEmpty, "\(n)") }
    }
    @Test func savesAndReads() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let a = Library(file: f)
        let song = Song(file: "x.mp3", originalName: "x.mp3", bytes: 9, title: "Beyonc\u{E9} song", artist: "A", duration: 60, loudness: Data(repeating: 9, count: 600))
        a.add(song); let c = a.newPlaylist(" Night bus ", songs: [song.id]); a.saveNow()
        let b = Library(file: f)
        #expect(b.songs == [song]); #expect(b.playlist(c.id)?.name == "Night bus"); #expect(b.has(name: "x.mp3", bytes: 9))
        #expect(b.search("beyonce").count == 1); #expect(b.search("zzz").isEmpty)
        b.delete(song.id); #expect(b.playlist(c.id)?.songs == [])
    }
    @Test func damagedLibraryIsKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("library.json"); try Data("nope".utf8).write(to: f)
        let l = Library(file: f)
        #expect(l.problem != nil); #expect(l.songs.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.contains("damaged") })
    }
    @Test func ringsDraw() {
        let l = Data((0..<600).map { UInt8(127 + 100 * sin(Double($0) / 30)) })
        #expect(RingCover.draw(loudness: l, size: 120, rings: 12, grain: true)?.width == 120)
        #expect(Loudness.bars(l, count: 74).count == 74)
    }
    @Test func recentSortsThreeWays() {
        let l = Library(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
        func song(_ t: String, added: Double, played: Double?, plays: Int?) -> Song {
            Song(file: t, originalName: t, bytes: 1, title: t, artist: "A", duration: 60, added: Date(timeIntervalSince1970: added), loudness: Data(),
                 played: played.map { Date(timeIntervalSince1970: $0) }, plays: plays)
        }
        for s in [song("a", added: 1, played: 50, plays: 1), song("b", added: 2, played: 10, plays: 9), song("c", added: 3, played: nil, plays: nil), song("d", added: 4, played: nil, plays: nil)] { l.add(s) }
        #expect(l.recent(.added).map(\.title) == ["d", "c", "b", "a"])
        #expect(l.recent(.played).map(\.title) == ["a", "b", "d", "c"])
        #expect(l.recent(.most).map(\.title) == ["b", "a", "d", "c"])
    }
    @Test func songsSavedBeforePlaysWereKeptStillOpen() throws {
        let old = #"{"id":"0024F6CF-C5CB-49E9-AFF4-FB120F7CA86B","file":"x.mp3","originalName":"x.mp3","bytes":1,"title":"T","artist":"A","duration":60,"added":0,"loudness":"","liked":true,"note":""}"#
        let s = try JSONDecoder().decode(Song.self, from: Data(old.utf8))
        #expect(s.liked); #expect(s.played == nil); #expect(s.plays == nil)
    }
    @Test func knowsDiscsFromPhotos() throws {
        let id = UUID(), l = Data((0..<600).map { UInt8(127 + 100 * sin(Double($0) / 30)) })
        defer { for s in [true, false] { try? FileManager.default.removeItem(at: Shelf.cover(id, small: s)) } }
        try Discs.make(id, loudness: l)
        #expect(Discs.isDisc(Shelf.cover(id, small: true))); #expect(Discs.isDisc(Shelf.cover(id, small: false)))
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        let grey = UIGraphicsImageRenderer(size: .init(width: 220, height: 220)).image { UIColor.darkGray.setFill(); $0.fill(.init(x: 0, y: 0, width: 220, height: 220)) }
        try #require(grey.jpegData(compressionQuality: 0.9)).write(to: photo)
        #expect(!Discs.isDisc(photo))
    }
    @Test func clocks() {
        #expect(Clock.short(270) == "4:30"); #expect(Clock.short(3729) == "1:02:09"); #expect(Clock.long(4800) == "1 hr 20 min"); #expect(Clock.short(.nan) == "0:00")
    }
}
