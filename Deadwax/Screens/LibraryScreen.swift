import SwiftUI

struct LibraryScreen: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell
    @Environment(Cleaner.self) private var cleaner
    @Namespace private var pill

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Library").font(.inter(30, .bold)).tracking(-0.9).accessibilityAddTraits(.isHeader)
                Spacer()
                if shell.shelf == .playlists { NewPlaylistMenu() }
            }
            .padding(.leading, 22).padding(.trailing, 12).frame(height: 56)
            HStack(spacing: 8) {
                ForEach(Shell.Shelf.allCases, id: \.self) { s in
                    let on = s == shell.shelf
                    Button { Buzz.tick.play(); withAnimation(.smooth(duration: 0.28)) { shell.shelf = s } } label: {
                        Text(s.rawValue).font(.inter(14, .semibold)).foregroundStyle(on ? .white : Color.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background { if on { Squircle(19).fill(Color.ink).matchedGeometryEffect(id: "on", in: pill) } }
                            .plate(Squircle(19), .light)
                    }
                    .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(EdgeInsets(top: 10, leading: 22, bottom: 10, trailing: 22))
            ScrollView {
                switch shell.shelf {
                case .songs: songs
                case .playlists: SortedPlaylists()
                }
            }
            .scrollIndicators(.hidden)
            .id(shell.shelf).transition(.opacity)
        }
        .background(.white)
    }

    private var songs: some View {
        let all = library.byTitle
        return LazyVStack(spacing: 0) {
            if all.isEmpty { Quiet("Songs you send from your Mac are kept here.") }
            if !cleaner.findings.isEmpty { cleanup }
            ForEach(all) { s in SongRow(song: s) { Buzz.firm.play(); player.play(all, from: s, list: "All songs", id: Shell.Page.all.list) } }
        }
    }
}

extension LibraryScreen {
    /// Only here while there is something to clean up.
    private var cleanup: some View {
        let n = cleaner.findings.count
        return Button { shell.open(.cleanup) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Clean up your library").font(.inter(15.5, .semibold))
                    Text(n == 1 ? "1 thing to look at" : "\(n) things to look at").font(.inter(14)).foregroundStyle(Color.grey).contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                Icon("right", 20).foregroundStyle(Color.grey)
            }
            .padding(.horizontal, 18).frame(minHeight: 68).plate(Squircle(26), .light)
        }
        .buttonStyle(Press()).opens(.cleanup)
        .padding(EdgeInsets(top: 4, leading: 22, bottom: 10, trailing: 22))
    }
}

struct SearchScreen: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @State private var text = ""

    var body: some View {
        let hits = library.search(text)
        VStack(spacing: 0) {
            Text("Search").font(.inter(30, .bold)).tracking(-0.9).accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).padding(.horizontal, 22)
            SearchField(hint: "Song, artist or note", text: $text).padding(EdgeInsets(top: 10, leading: 22, bottom: 10, trailing: 22))
            ScrollView {
                LazyVStack(spacing: 0) {
                    if text.isEmpty { Quiet("Find a song by its title, who made it, or a note you scratched on it.") }
                    else if hits.isEmpty { Quiet("Nothing called \u{201C}\(text)\u{201D} on this iPhone.") }
                    ForEach(hits) { s in SongRow(song: s) { Buzz.firm.play(); player.playNow(s) } }
                }
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        }
        .background(.white)
    }
}
