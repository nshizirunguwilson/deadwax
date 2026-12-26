import Foundation
import Testing
@testable import Deadwax

struct PlayQueueTests {
    let s = (0..<6).map { _ in UUID() }
    /// The macro cannot call functions that change a value, so they go through here.
    func yes(_ ok: Bool, at: SourceLocation = #_sourceLocation) { #expect(ok, sourceLocation: at) }
    func started(_ i: Int = 0) -> PlayQueue { var q = PlayQueue(); q.start(s, at: i); return q }
    func names(_ q: PlayQueue) -> [Int] { q.next.map { s.firstIndex(of: $0.song)! } }

    @Test func startsInTheMiddle() {
        let q = started(2)
        #expect(q.current?.song == s[2]); #expect(names(q) == [3, 4, 5]); #expect(q.played.count == 2)
    }
    @Test func movesDownAndUp() {
        var q = started()
        q.move(q.next[0].id, to: 3, queued: false); #expect(names(q) == [2, 3, 4, 1, 5])
        q.move(q.next[4].id, to: 0, queued: false); #expect(names(q) == [5, 2, 3, 4, 1])
        q.move(q.next[0].id, to: 99, queued: false); #expect(names(q) == [2, 3, 4, 1, 5]); #expect(q.queued == 0)
    }
    @Test func placesInAnExactGap() {
        var q = started()
        q.place(s[0], at: 2); #expect(names(q) == [1, 2, 0, 3, 4, 5])
        q.place(s[0], at: 6); #expect(names(q) == [1, 2, 0, 3, 4, 5, 0])
    }
    @Test func placingInAnEmptyQueueStartsIt() {
        var q = PlayQueue(); q.playNext([s[1], s[2]])
        #expect(q.current != nil); #expect(q.next.count == 1)
    }
    @Test func nextAndLastKeepOrder() {
        var q = started(4)
        q.playNext([s[0], s[1]]); #expect(names(q) == [0, 1, 5])
        q.enqueue([s[2], s[3]]); #expect(names(q) == [0, 1, 2, 3, 5]); #expect(q.queued == 4)
    }
    @Test func removeClearUndo() {
        var q = started()
        q.remove(q.next[1].id); #expect(names(q) == [1, 3, 4, 5])
        q.undo(); #expect(names(q) == [1, 2, 3, 4, 5]); #expect(q.undoable == nil)
        q.clear(); #expect(names(q) == [1, 2, 3, 4, 5])
        q.enqueue([s[0]]); q.clear(); #expect(names(q) == [1, 2, 3, 4, 5]); #expect(q.queued == 0)
        q.undo(); #expect(names(q) == [0, 1, 2, 3, 4, 5]); #expect(q.queued == 1)
    }
    @Test func movesBetweenTheTwoParts() {
        var q = started(); q.enqueue([s[0]])
        q.move(q.next[3].id, to: 1, queued: true); #expect(names(q) == [0, 3, 1, 2, 4, 5]); #expect(q.queued == 2)
        q.move(q.next[0].id, to: 1, queued: false); #expect(names(q) == [3, 0, 1, 2, 4, 5]); #expect(q.queued == 1)
        q.place(s[5], at: 1); #expect(q.queued == 2); q.place(s[5], at: 4); #expect(q.queued == 2)
    }
    @Test func aNewListKeepsYourQueue() {
        var q = started(); q.enqueue([s[5], s[4]])
        q.start(Array(s[0..<3]), from: "Night bus"); #expect(names(q) == [5, 4, 1, 2]); #expect(q.queued == 2); #expect(q.source == "Night bus")
        q.startShuffled(s, from: "All songs"); #expect(names(q).prefix(2) == [5, 4]); #expect(q.queued == 2); #expect(q.next.count == 7)
        q.setShuffled(false); #expect(names(q).prefix(2) == [5, 4])
    }
    @Test func pickingFromTheListLeavesYourQueue() {
        var q = started(); q.enqueue([s[5], s[4]])
        q.jump(to: q.next[4].id); #expect(q.current?.song == s[3]); #expect(names(q) == [5, 4, 4, 5]); #expect(q.queued == 2)
        q.jump(to: q.next[1].id); #expect(q.current?.song == s[4]); #expect(q.queued == 0)
        yes(q.back()); #expect(q.current?.song == s[5]); #expect(q.queued == 1)
    }
    @Test func backKeepsYourSongsInFront() {
        var q = started(1); q.enqueue([s[5]])
        yes(q.back()); #expect(names(q) == [5, 1, 2, 3, 4, 5]); #expect(q.queued == 1)
    }
    @Test func queuedSongsDoNotRepeat() {
        var q = PlayQueue(); q.start([s[0], s[1]]); q.enqueue([s[2]]); q.repeating = .all
        yes(q.skip()); yes(q.skip()); yes(q.skip()); #expect(q.current?.song == s[0]); #expect(names(q) == [1])
    }
    @Test func opensAQueueSavedByTheFirstVersion() throws {
        let old = #"{"id":"\#(s[0])","song":"\#(s[1])"}"#
        #expect(try JSONDecoder().decode(PlayQueue.Slot.self, from: Data(old.utf8)) == .init(id: s[0], song: s[1]))
    }
    @Test func skipBackJump() {
        var q = started()
        yes(q.skip()); yes(q.back()); #expect(q.current?.song == s[0]); #expect(names(q) == [1, 2, 3, 4, 5])
        q.jump(to: q.next[2].id); #expect(q.current?.song == s[3]); #expect(q.played.count == 3)
        yes(q.skip()); yes(q.skip()); yes(!q.skip()); #expect(q.current?.song == s[5])
    }
    @Test func playNowKeepsTheQueue() {
        var q = started(1); q.playNow(s[5])
        #expect(q.current?.song == s[5]); #expect(names(q) == [2, 3, 4, 5]); #expect(q.played.last?.song == s[1])
        yes(q.back()); #expect(q.current?.song == s[1])
        var e = PlayQueue(); e.playNow(s[0]); #expect(e.current?.song == s[0]); #expect(e.next.isEmpty)
    }
    @Test func repeats() {
        var q = started(5); q.repeating = .one
        yes(q.finish()); #expect(q.current?.song == s[5])
        q.repeating = .all; yes(q.finish()); #expect(q.current?.song == s[0]); #expect(q.next.count == 5)
    }
    @Test func shuffleAndBack() {
        var q = started(1); q.setShuffled(true)
        #expect(Set(names(q)) == [2, 3, 4, 5])
        q.playNext([s[0]]); q.setShuffled(false); #expect(names(q) == [0, 2, 3, 4, 5])
    }
    @Test func shuffledStartHoldsEverySong() {
        var q = PlayQueue(); q.startShuffled(s)
        #expect(Set([q.current!.song] + q.next.map(\.song)) == Set(s)); #expect(q.played.isEmpty)
    }
    @Test func forgetsDeletedSongs() {
        var q = started(1)
        yes(q.forget { $0 != s[1] && $0 != s[3] }); #expect(q.current?.song == s[2]); #expect(names(q) == [4, 5])
    }
    @Test func knowsWhichListPlays() throws {
        let s = (0..<4).map { _ in UUID() }; var q = PlayQueue()
        q.start(s, from: "A", list: "all"); q.enqueue([s[0]]); q.playNow(s[2]); #expect(q.list == "all")
        #expect(try JSONDecoder().decode(PlayQueue.self, from: JSONEncoder().encode(q)).list == "all")
        q.start(s, from: "Recently played"); #expect(q.list == nil)
        // Queues saved before lists had an id still open.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(q)) as! [String: Any]; old["list"] = nil
        #expect(try JSONDecoder().decode(PlayQueue.self, from: JSONSerialization.data(withJSONObject: old)) == q)
    }
}
