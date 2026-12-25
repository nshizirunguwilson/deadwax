import SwiftUI

struct HomeScreen: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell
    @AppStorage("recent") private var sort = Recent.played

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Deadwax").font(.inter(30, .bold)).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Spacer()
                    IconButton("queue", "Open queue", buzz: nil) { shell.showQueue(true) }
                }
                .padding(.leading, 22).padding(.trailing, 12).frame(height: 56)
                if library.songs.isEmpty { empty } else { full }
            }
        }
        .scrollIndicators(.hidden)
        .background(.white)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No songs yet").font(.inter(20, .bold)).tracking(-0.4)
            Text("Send some from your Mac over Wi-Fi. It takes a browser and nothing else.")
                .font(.inter(15)).lineSpacing(4).foregroundStyle(Color.grey)
            WideButton(icon: "recv", title: "Receive songs", dark: true, buzz: nil) { shell.go(.receive) }.padding(.top, 14)
        }
        .padding(.horizontal, 22).padding(.top, 40)
    }

    @ViewBuilder private var full: some View {
        HStack {
            SectionTitle("Recent")
            Spacer()
            Menu {
                Picker("Sort by", selection: Binding { sort } set: { new in Buzz.tick.play(); withAnimation(.smooth(duration: 0.3)) { sort = new } }) {
                    ForEach(Recent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(sort.rawValue).font(.inter(14, .semibold)).fixedSize()
                    Icon("down", 16)
                }
                .foregroundStyle(Color.grey).frame(height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Sort by").accessibilityValue(sort.rawValue)
        }
        .padding(EdgeInsets(top: 8, leading: 22, bottom: 6, trailing: 22))
        let recent = Array(library.recent(sort).prefix(12))
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(recent) { song in
                    Button { Buzz.firm.play(); player.play(recent, from: song, list: sort.rawValue) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Cover(song: song.id, size: 140, radius: 35, lift: .card).padding(.bottom, 9)
                            Text(song.title).font(.inter(15, .semibold))
                            Text(song.artist).font(.inter(13)).foregroundStyle(Color.grey)
                        }
                        .lineLimit(1).frame(width: 140, alignment: .leading)
                    }
                    .buttonStyle(Press())
                    .contextMenu { SongActions(song: song) }
                }
            }
            .padding(.horizontal, 22)
            .animation(.smooth(duration: 0.35), value: recent.map(\.id))
        }
        .id(sort).transition(.opacity)
        .scrollIndicators(.hidden).scrollClipDisabled()
        .contentMargins(.bottom, 0, for: .scrollContent)
        .frame(height: 192)

        HStack {
            SectionTitle("Playlists")
            Spacer()
            NewPlaylistMenu(size: 22)
        }
        .padding(EdgeInsets(top: 14, leading: 22, bottom: 0, trailing: 12))
        PlaylistRows()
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

struct PlaylistRows: View {
    @Environment(Library.self) private var library
    @Environment(Shell.self) private var shell

    var body: some View {
        LazyVStack(spacing: 0) {
            if !library.liked.isEmpty { row("Liked", library.liked, .liked) }
            ForEach(library.playlists) { c in row(c.name, library.songs(in: c), .playlist(c.id), fills: c.rule != nil) }
            if library.playlists.isEmpty, library.liked.isEmpty {
                Text("Put songs together and keep them. Tap + to make your first playlist.")
                    .font(.inter(14)).lineSpacing(3).foregroundStyle(Color.grey)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 6)
            }
        }
    }

    private func row(_ name: String, _ songs: [Song], _ page: Shell.Page, fills: Bool = false) -> some View {
        Button { shell.open(page) } label: {
            HStack(spacing: 14) {
                Cover(song: songs.first?.id, size: 50, radius: 22, lift: .thumb).opens(page)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.inter(15.5, .semibold))
                    Text((fills ? "Fills itself  \u{2022}  " : "") + (songs.isEmpty ? "Empty" : "\(Clock.count(songs.count))  \u{2022}  \(Clock.long(songs.reduce(0) { $0 + $1.duration }))"))
                        .font(.inter(14)).foregroundStyle(Color.grey)
                }
                .lineLimit(1)
                Spacer()
                Icon("right", 20).foregroundStyle(Color.grey)
            }
            .padding(.horizontal, 22).frame(minHeight: 64)
        }
        .buttonStyle(Press())
    }
}
