import Foundation
import Testing
@testable import Deadwax

struct HighlightTests {
    /// A 200 second song at one loudness, louder between two moments.
    private func song(loud: Range<Int>, _ level: UInt8 = 230, base: UInt8 = 90) -> Data {
        Data((0..<600).map { loud.contains($0 / 3) ? level : base })
    }

    @Test func startsWhereTheSongLifts() {
        let p = Highlight.part(of: song(loud: 80..<120), lasting: 200)
        #expect(abs(p.start - 80) <= 1.5)
        #expect(p.length == 20)
    }
    @Test func leavesOutIntroAndEnding() {
        for loud in [0..<15, 185..<200] {
            let p = Highlight.part(of: song(loud: loud), lasting: 200)
            #expect(p.start >= 20 && p.start + p.length <= 180)
        }
    }
    @Test func evenSongStartsEarly() {
        #expect(Highlight.part(of: Data(repeating: 200, count: 600), lasting: 200).start == 20)
    }
    @Test func shortSongIsHeardInsideItsRange() {
        let p = Highlight.part(of: Data(repeating: 200, count: 600), lasting: 20)
        #expect(abs(p.start - 2) < 0.001 && abs(p.length - 16) < 0.001)
        #expect(Highlight.part(of: Data(), lasting: 0).length == 0)
        #expect(Highlight.part(of: Data(), lasting: 200).start == 20)
    }
}
