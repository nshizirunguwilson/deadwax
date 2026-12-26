import SwiftUI

/// What is on screen: tab, open pages, sheets.
@Observable
final class Shell {
    enum Tab: CaseIterable { case home, search, library, receive }
    enum Page: Hashable {
        case all, liked, playlist(UUID), playlists, cleanup
        /// How the queue knows which list is playing.
        var list: String? {
            switch self {
            case .all: "all"
            case .liked: "liked"
            case .playlist(let id): id.uuidString
            case .playlists, .cleanup: nil
            }
        }
    }
    enum Shelf: String, CaseIterable { case songs = "Songs", playlists = "Playlists" }
    enum Sheet: Identifiable, Hashable {
        case edit(UUID), tidy(Cleanup.Fix), newPlaylist([UUID]), smart(UUID?), rename(UUID), fill(UUID), saveQueue, pickForQueue, between, help
        var id: Self { self }
    }

    /// Songs being chosen in a playlist.
    struct Picking {
        /// The playlist they can be taken out of. Nil when it fills itself.
        var playlist: UUID?
        var liked = false
        /// Everything in the list, in the order shown.
        var list: [UUID]
        var chosen: Set<UUID> = []
        var undo: (() -> Void)?
        var inOrder: [UUID] { list.filter(chosen.contains) }
    }

    /// While this is set, a bar of actions takes the place of the mini player.
    var picking: Picking?
    var tab = Tab.home
    var paths: [Tab: [Page]] = [:]
    var shelf = Shelf.songs
    var nowOpen = false
    var queueOpen = false
    /// The song waiting to be put somewhere in the queue.
    var placing: UUID?
    var sheet: Sheet?
    var deleting: Song? { didSet { if deleting != nil { Buzz.warn.play() } } }
    private(set) var word: String?
    @ObservationIgnored private var hush: Task<Void, Never>?

    func open(_ page: Page) {
        Buzz.tap.play()
        paths[tab, default: []].append(page)
    }

    func go(_ to: Tab) {
        let covered = nowOpen || queueOpen
        Buzz.tick.play()
        withAnimation(.smooth(duration: 0.38)) { nowOpen = false; queueOpen = false; placing = nil; picking = nil }
        // Tapping the tab you are on goes back to its first page.
        if to == tab, !covered { paths[to] = [] }
        withAnimation(.smooth(duration: 0.3)) { tab = to }
    }

    func showNow(_ on: Bool) {
        Buzz.soft.play()
        withAnimation(.smooth(duration: 0.42)) { nowOpen = on }
    }

    func showQueue(_ on: Bool) {
        Buzz.soft.play()
        withAnimation(.smooth(duration: 0.36)) { queueOpen = on; if !on { placing = nil } }
    }

    func place(_ song: UUID) {
        withAnimation(.smooth(duration: 0.32)) { placing = song; queueOpen = true }
        Buzz.soft.play()
    }

    /// A short word at the top of the screen.
    func say(_ text: String, _ buzz: Buzz = .done) {
        buzz.play()
        withAnimation(.smooth(duration: 0.25)) { word = text }
        AccessibilityNotification.Announcement(text).post()
        hush?.cancel()
        hush = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.25)) { word = nil } }
        }
    }
}
