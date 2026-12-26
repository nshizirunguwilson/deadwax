import SwiftUI

/// One playlist, the songs you like, or every song.
struct PlaylistScreen: View {
    let page: Shell.Page
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var finding = false
    @State private var text = ""
    @State private var asking = false
    /// How Liked and All songs are sorted. Playlists keep their own.
    @AppStorage("likedOrder") private var likedOrder = Order.title
    @AppStorage("allOrder") private var allOrder = Order.title

    private var playlist: Playlist? { if case .playlist(let id) = page { library.playlist(id) } else { nil } }
    private var songs: [Song] {
        switch page {
        case .playlist(let id): library.playlist(id).map { library.songs(in: $0) } ?? []
        case .liked: library.sorted(library.liked, by: likedOrder)
        case .all, .playlists, .cleanup: library.sorted(library.songs, by: allOrder)
        }
    }
    private var name: String {
        switch page {
        case .playlist: playlist?.name ?? "Playlist"
        case .liked: "Liked"
        case .all, .playlists, .cleanup: "All songs"
        }
    }

    private var fills: Bool { playlist?.rule != nil }
    private var order: Order { page == .liked ? likedOrder : page == .all ? allOrder : playlist?.order ?? .own }
    private func sort(_ new: Order) {
        Buzz.tick.play()
        withAnimation(.smooth(duration: 0.3)) {
            if let playlist { library.change(playlist.id) { $0.order = new == .own ? nil : new } }
            else if page == .liked { likedOrder = new } else { allOrder = new }
        }
    }
    private func title(_ order: Order) -> String { order == .own && fills ? "Default order" : order.name }

    /// How the queue names it.
    private var list: String { page == .liked ? "Liked songs" : name }

    var body: some View {
        let songs = songs
        let shown = text.isEmpty ? songs : { let hits = Set(library.search(text).map(\.id)); return songs.filter { hits.contains($0.id) } }()
        ZStack {
            if shell.picking != nil {
                PickList(songs: songs, playlist: fills ? nil : playlist?.id, sorted: order != .own, unsort: { sort(.own) })
                    .transition(.opacity)
            } else { reading(songs, shown).transition(.opacity) }
        }
        .background(.white)
        .onChange(of: songs.map(\.id)) { _, now in
            shell.picking?.list = now
            shell.picking?.chosen.formIntersection(now)
        }
        .onDisappear { withAnimation(.smooth(duration: 0.3)) { shell.picking = nil } }
        .confirmationDialog("Delete \(name)?", isPresented: $asking, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) { if let playlist { Buzz.firm.play(); dismiss(); library.deletePlaylist(playlist.id) } }
        } message: { Text("The songs stay on this iPhone.") }
    }

    private func reading(_ songs: [Song], _ shown: [Song]) -> some View {
        VStack(spacing: 0) {
            HStack {
                IconButton("left", "Back") { dismiss() }
                Spacer()
                IconButton(finding ? "x" : "search", finding ? "Close search" : "Search these songs") {
                    withAnimation(.smooth(duration: 0.22)) { finding.toggle(); text = "" }
                }
            }
            .padding(.horizontal, 12).frame(height: 52)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if finding { SearchField(hint: "Search \(name)", text: $text).padding(.horizontal, 22).padding(.vertical, 10) }
                    else {
                        hero(songs)
                        HStack(spacing: 14) {
                            WideButton(icon: "playo", title: "Play", dark: true, buzz: .firm) { player.play(songs, list: list, id: page.list) }
                            WideButton(icon: "shuffle", title: "Shuffle", buzz: .firm) { player.shuffle(songs, list: list, id: page.list) }
                        }
                        .disabled(songs.isEmpty).opacity(songs.isEmpty ? 0.4 : 1)
                        .padding(EdgeInsets(top: 24, leading: 22, bottom: 8, trailing: 22))
                        if !songs.isEmpty { tools(songs) }
                    }
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, song in
                        row(song, i, in: songs)
                    }
                    if songs.isEmpty, fills {
                        Quiet("No songs fit right now. This playlist fills up by itself when some do.")
                    } else if songs.isEmpty, playlist != nil {
                        Quiet("This playlist is empty. Add some songs to it.")
                        WideButton(icon: "plus", title: "Add songs", dark: true) { if let playlist { shell.sheet = .fill(playlist.id) } }
                            .padding(.horizontal, 72).padding(.top, 20)
                    } else if shown.isEmpty { Quiet("No match in here.") }
                }
            }
            .scrollIndicators(.hidden)
            .animation(.smooth(duration: 0.3), value: songs.map(\.id))
        }
    }

    /// How it is sorted, and the way into choosing and moving songs.
    private func tools(_ songs: [Song]) -> some View {
        HStack {
            Menu {
                Picker("Sort by", selection: Binding { order } set: { sort($0) }) {
                    ForEach(Order.allCases.filter { (page != .liked && page != .all) || $0 != .own }, id: \.self) { Text(title($0)).tag($0) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(title(order)).font(.inter(14, .semibold)).fixedSize()
                    Icon("down", 16)
                }
                .foregroundStyle(Color.grey).frame(height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Sort by").accessibilityValue(title(order))
            Spacer()
            Button(playlist != nil && !fills ? "Edit" : "Select") {
                Buzz.soft.play()
                withAnimation(.smooth(duration: 0.3)) {
                    shell.picking = .init(playlist: fills ? nil : playlist?.id, liked: page == .liked, list: songs.map(\.id))
                }
            }
            .font(.inter(14, .semibold)).frame(minWidth: 44, minHeight: 44, alignment: .trailing).buttonStyle(Press())
        }
        .padding(.horizontal, 22).padding(.bottom, 4)
    }

    private func hero(_ songs: [Song]) -> some View {
        HStack(spacing: 22) {
            Cover(song: songs.first?.id, size: 128, radius: 38, lift: .card)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(playlist != nil ? "Playlist \u{2022} " : "")\(Clock.count(songs.count)) \u{2022} \(Clock.long(songs.reduce(0) { $0 + $1.duration }))")
                    .font(.inter(13)).foregroundStyle(Color.grey).lineLimit(1).minimumScaleFactor(0.8)
                Text(name).font(.inter(30, .bold)).tracking(-0.75).lineLimit(2).minimumScaleFactor(0.6)
                    .padding(.top, 5).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                if playlist != nil { Text(playlist?.rule.map { $0.name == name ? "Fills itself" : "Fills itself: \($0.name)" } ?? "Made by you").lineLimit(2).font(.inter(15)).foregroundStyle(Color.grey) }
                HStack(spacing: 4) {
                    if let playlist, !fills { IconButton("save", "Add songs") { shell.sheet = .fill(playlist.id) } }
                    IconButton("queue", "Add all to queue", buzz: nil) {
                        player.arrange { $0.enqueue(songs.map(\.id)) }
                        shell.say("\(Clock.count(songs.count)) added to the queue")
                    }
                    .disabled(songs.isEmpty)
                    if let playlist {
                        Menu {
                            Button(fills ? "Edit what goes in" : "Rename") { shell.sheet = fills ? .smart(playlist.id) : .rename(playlist.id) }
                            Button("Delete playlist", role: .destructive) { Buzz.warn.play(); asking = true }
                        } label: { Icon("dots").frame(width: 44, height: 44).contentShape(.rect) }
                            .accessibilityLabel("More for \(name)")
                    }
                }
                .padding(.leading, -10).padding(.top, 6).padding(.bottom, -8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.top, 12)
    }

    private func row(_ song: Song, _ i: Int, in songs: [Song]) -> some View {
        let on = player.song?.id == song.id
        return HStack(spacing: 0) {
            Button { Buzz.firm.play(); player.play(songs, from: song, list: list, id: page.list) } label: {
                HStack(spacing: 0) {
                    Group {
                        if on { SpinningCover(song: song, size: 36, radius: 16) } else { Text(String(format: "%02d", i + 1)).font(.inter(15, .medium)).monospacedDigit() }
                    }
                    .frame(width: 46, alignment: .leading)
                    SongWords(song: song)
                }
            }
            .buttonStyle(Press())
            if on { Bars().foregroundStyle(Color.ink).transition(.scale(0.4).combined(with: .opacity)) }
            SongMenu(song: song, playlist: fills ? nil : playlist?.id)
        }
        .padding(.leading, 22).padding(.trailing, 14)
        .frame(minHeight: 62)
        .background(alignment: .leading) {
            if on { Squircle(25).fill(Color.light).padding(.horizontal, 10).transition(.opacity) }
        }
        .animation(.smooth(duration: 0.3), value: on)
    }
}
