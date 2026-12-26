import SwiftUI

struct HomeScreen: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell
    /// How many playlists fit here before the rest move to their own page.
    private static let most = 5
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
            if library.playlists.count + (library.liked.isEmpty ? 1 : 2) > Self.most {
                Button("See all") { shell.open(.playlists) }
                    .font(.inter(14, .semibold)).foregroundStyle(Color.grey)
                    .frame(minWidth: 44, minHeight: 44).contentShape(.rect).buttonStyle(Press())
                    .accessibilityLabel("See all playlists")
            }
            NewPlaylistMenu(size: 22)
        }
        .padding(EdgeInsets(top: 14, leading: 22, bottom: 0, trailing: 12))
        PlaylistRows(by: .played, most: Self.most)
    }
}
