import SwiftUI

/// Every playlist, for when Home has no room for them all.
struct PlaylistsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var finding = false
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                IconButton("left", "Back") { dismiss() }
                Spacer()
                IconButton(finding ? "x" : "search", finding ? "Close search" : "Search playlists") {
                    withAnimation(.smooth(duration: 0.22)) { finding.toggle(); text = "" }
                }
                NewPlaylistMenu()
            }
            .padding(.horizontal, 12).frame(height: 52)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if finding { SearchField(hint: "Search playlists", text: $text).padding(.horizontal, 22).padding(.vertical, 10) }
                    else {
                        Text("All playlists").font(.inter(30, .bold)).tracking(-0.9).accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, 22).padding(.top, 6)
                    }
                    SortedPlaylists(text: text)
                }
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        }
        .background(.white)
    }
}

/// The plus: a playlist you fill, or one that fills itself.
struct NewPlaylistMenu: View {
    var size: CGFloat = 24
    @Environment(Shell.self) private var shell
    var body: some View {
        Menu {
            Button("New playlist") { shell.sheet = .newPlaylist([]) }
            Button("Playlist that fills itself") { shell.sheet = .smart(nil) }
        } label: { Icon("plus", size).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel("New playlist")
    }
}

/// All playlists with a way to sort them, the same in Library and on the All playlists page.
struct SortedPlaylists: View {
    var text = ""
    @Environment(Library.self) private var library
    @AppStorage("playlistOrder") private var order = Stack.played

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if library.playlists.count > 1, text.isEmpty {
                Menu {
                    Picker("Sort by", selection: Binding { order } set: { new in Buzz.tick.play(); withAnimation(.smooth(duration: 0.3)) { order = new } }) {
                        ForEach(Stack.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(order.rawValue).font(.inter(14, .semibold)).fixedSize()
                        Icon("down", 16)
                    }
                    .foregroundStyle(Color.grey).frame(height: 44).contentShape(.rect)
                }
                .accessibilityLabel("Sort by").accessibilityValue(order.rawValue)
                .padding(.horizontal, 22)
            }
            PlaylistRows(by: order, text: text)
        }
    }
}

/// All songs and Liked first, then your playlists.
struct PlaylistRows: View {
    let by: Stack
    /// The most rows to show. Nil shows them all.
    var most: Int?
    var text = ""
    @Environment(Library.self) private var library
    @Environment(Shell.self) private var shell
    @Environment(\.scenePhase) private var phase
    @AppStorage("likedOrder") private var likedOrder = Order.title
    @AppStorage("allOrder") private var allOrder = Order.title
    /// The order when the list came on screen. Starting a playlist must not move its row from under your finger.
    @State private var settled: [UUID]?

    private struct Row: Identifiable {
        let id: Shell.Page, name: String, songs: [Song]
        var fills = false
    }

    private var rows: [Row] {
        var out: [Row] = []
        if !library.songs.isEmpty { out.append(Row(id: .all, name: "All songs", songs: library.sorted(library.songs, by: allOrder))) }
        if !library.liked.isEmpty { out.append(Row(id: .liked, name: "Liked", songs: library.sorted(library.liked, by: likedOrder))) }
        let own = settled.map { $0.compactMap { library.playlist($0) } } ?? library.playlists(by: by)
        // Only the rows that show need their songs worked out.
        let room = most.map { max(0, $0 - out.count) } ?? own.count
        out += own.filter { text.isEmpty || $0.name.localizedStandardContains(text) }.prefix(room)
            .map { Row(id: .playlist($0.id), name: $0.name, songs: library.songs(in: $0), fills: $0.rule != nil) }
        return text.isEmpty ? out : out.filter { $0.name.localizedStandardContains(text) }
    }

    var body: some View {
        let rows = rows
        LazyVStack(spacing: 0) {
            ForEach(rows) { PlaylistRow(page: $0.id, name: $0.name, songs: $0.songs, fills: $0.fills) }
            if rows.isEmpty, !text.isEmpty { Quiet("No playlist called \u{201C}\(text)\u{201D}.") }
            if library.playlists.isEmpty, library.liked.isEmpty, text.isEmpty {
                Text("Put songs together and keep them. Tap + to make your first playlist.")
                    .font(.inter(14)).lineSpacing(3).foregroundStyle(Color.grey)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 6)
            }
        }
        .onAppear(perform: settle)
        .onChange(of: by) { withAnimation(.smooth(duration: 0.3)) { settle() } }
        .onChange(of: library.playlists.map { "\($0.id)\($0.name)" }) { withAnimation(.smooth(duration: 0.3)) { settle() } }
        .onChange(of: shell.tab) { settle() }
        .onChange(of: phase) { if phase == .active { settle() } }
    }

    private func settle() { settled = library.playlists(by: by).map(\.id) }
}

/// Tap the disc to play it, the rest to open it.
private struct PlaylistRow: View {
    let page: Shell.Page
    let name: String
    let songs: [Song]
    let fills: Bool
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        let on = page.list == player.queue.list && player.song != nil
        HStack(spacing: 0) {
            Button {
                Buzz.firm.play()
                // All songs is for hearing anything at all, so it always comes mixed.
                if let id = page.list { player.tap(songs, list: page == .liked ? "Liked songs" : name, id: id, mixed: page == .all) }
            } label: {
                disc(on).padding(.leading, 22).padding(.trailing, 7).frame(minHeight: 64).contentShape(.rect)
            }
            .buttonStyle(Press())
            .disabled(songs.isEmpty)
            .accessibilityLabel(on && player.playing ? "Pause \(name)" : "Play \(name)")
            Button { shell.open(page) } label: {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.inter(15.5, .semibold))
                        Text((fills ? "Fills itself  \u{2022}  " : "") + (songs.isEmpty ? "Empty" : "\(Clock.count(songs.count))  \u{2022}  \(Clock.long(songs.reduce(0) { $0 + $1.duration }))"))
                            .font(.inter(14)).foregroundStyle(Color.grey)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Icon("right", 20).foregroundStyle(Color.grey)
                }
                .padding(.leading, 7).padding(.trailing, 22).frame(minHeight: 64).contentShape(.rect)
            }
            .buttonStyle(Press())
        }
    }

    @ViewBuilder private func disc(_ on: Bool) -> some View {
        Group {
            if let first = songs.first {
                let hole = RingCover.hole(first.loudness)
                Group {
                    if on { SpinningCover(song: first, size: 50, radius: 22, lift: .thumb) } else { Cover(song: first.id, size: 50, radius: 22, lift: .thumb) }
                }
                // The label of the record. It sits on the hole, so the disc turns around it.
                .overlay {
                    Swap(on: "pause", off: "play", isOn: on && player.playing, size: 11).foregroundStyle(Color.ink)
                        .frame(width: 20, height: 20).background(.white, in: .circle)
                        .position(x: 50 * hole.x, y: 50 * hole.y)
                }
            } else { Cover(song: nil, size: 50, radius: 22, lift: .thumb) }
        }
        .opens(page)
    }
}
