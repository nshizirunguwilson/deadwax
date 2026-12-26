import SwiftUI

@main
struct DeadwaxApp: App {
    @State private var library: Library
    @State private var player: Player
    @State private var previewer: Previewer
    @State private var receiver: Receiver
    @State private var shell = Shell()
    @State private var cleaner = Cleaner()

    init() {
        let l = Library()
        _library = State(initialValue: l)
        let p = Player(library: l)
        _player = State(initialValue: p)
        _previewer = State(initialValue: Previewer(player: p))
        _receiver = State(initialValue: Receiver(library: l))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library).environment(player).environment(previewer).environment(receiver).environment(shell).environment(cleaner)
                .preferredColorScheme(.light)
                .tint(.ink)
                .menuOrder(.fixed)
                .foregroundStyle(Color.ink)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Previewer.self) private var previewer
    @Environment(Receiver.self) private var receiver
    @Environment(Shell.self) private var shell
    @Environment(Cleaner.self) private var cleaner
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var shell = shell
        GeometryReader { g in
            let foot = Dock.foot(g.safeAreaInsets.bottom)
            ZStack(alignment: .bottom) {
                pages
                DockFade(height: Dock.top(foot) + (player.song == nil && shell.picking == nil ? 24 : Dock.gap + MiniPlayer.height + 20))
                ZStack(alignment: .bottom) {
                    if shell.picking != nil {
                        PickBar().padding(.horizontal, Dock.side).offset(y: -(Dock.top(foot) + Dock.gap))
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if player.song != nil {
                        MiniPlayer().padding(.horizontal, Dock.side).offset(y: -(Dock.top(foot) + Dock.gap)).accessibilityHidden(shell.nowOpen || shell.queueOpen)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.smooth(duration: 0.4), value: player.song == nil)
                Rising(rise: shell.nowOpen ? 1 : 0, foot: foot).allowsHitTesting(shell.nowOpen)
                    .accessibilityHidden(!shell.nowOpen || shell.queueOpen).zIndex(1)
                if shell.queueOpen { QueueScreen(foot: foot).transition(.move(edge: .bottom)).zIndex(2) }
                TabBar().padding(.horizontal, Dock.side).padding(.bottom, foot).zIndex(3)
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .overlay(alignment: .top) { word }
        }
        .ignoresSafeArea(.keyboard)
        .background(.white)
        .sheet(item: $shell.sheet) { SheetView(sheet: $0) }
        .confirmationDialog("Delete \u{201C}\(shell.deleting?.title ?? "")\u{201D}?", isPresented: Binding { shell.deleting != nil } set: { if !$0 { shell.deleting = nil } },
                            titleVisibility: .visible, presenting: shell.deleting) { song in
            Button("Delete from iPhone", role: .destructive) { Buzz.firm.play(); withAnimation(.smooth(duration: 0.3)) { player.delete(song) } }
        } message: { _ in Text("The copy on your Mac stays where it is.") }
        .alert("Something went wrong", isPresented: Binding { trouble != nil } set: { if !$0 { player.problem = nil; library.problem = nil } }) {
            Button("OK") {}
        } message: { Text(trouble ?? "") }
        .task { await Discs.replacePhotos(library.songs) { Cover.changed($0) } }
        .task { await library.findSilence() }
        .task(id: library.renamed) { await cleaner.look(at: library) }
        .onChange(of: shell.tab) { door() }
        .onChange(of: receiver.idle) { _, idle in
            if idle, receiver.settled > 0 { Buzz.done.play() }
            door()
        }
        .onChange(of: receiver.settled) { was, now in if now > was, !receiver.idle { Buzz.tap.play() } }
        .onChange(of: trouble) { if trouble != nil { Buzz.fail.play() } }
        .onChange(of: phase) {
            switch phase {
            case .active: receiver.refresh()
            case .background: previewer.close(); library.saveNow(); player.remember()
            default: break
            }
        }
    }

    private var trouble: String? { player.problem ?? library.problem }

    /// The server is on only on the Receive screen, or until the songs already on their way are in.
    private func door() {
        if shell.tab == .receive { receiver.start() } else if receiver.idle { receiver.stop() }
    }

    private var pages: some View {
        ZStack {
            TabPage(tab: .home) { HomeScreen() }
            TabPage(tab: .search) { SearchScreen() }
            TabPage(tab: .library) { LibraryScreen() }
            TabPage(tab: .receive) { ReceiveScreen() }
        }
        .contentMargins(.bottom, player.song == nil && shell.picking == nil ? 100 : 108 + MiniPlayer.height, for: .scrollContent)
    }

    @ViewBuilder private var word: some View {
        if let w = shell.word {
            Text(w).font(.inter(14, .semibold)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 20).frame(height: 42)
                .plate(Squircle(18), .ink, .card)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }
}

/// One tab with its own pages. Tabs stay alive, and slide a little towards the side they sit on.
private struct TabPage<Root: View>: View {
    let tab: Shell.Tab
    @ViewBuilder let root: Root
    @Environment(Shell.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var zoom

    var body: some View {
        let on = shell.tab == tab, all = Shell.Tab.allCases
        NavigationStack(path: Binding { shell.paths[tab] ?? [] } set: { shell.paths[tab] = $0 }) {
            root
                // Rows on the All playlists page open the same pages, so here they step aside.
                .environment(\.zoom, shell.paths[tab]?.first == .playlists ? nil : zoom)
                .toolbar(.hidden, for: .navigationBar)
                .background(SwipeBack())
                .navigationDestination(for: Shell.Page.self) {
                    page($0).toolbar(.hidden, for: .navigationBar).background(SwipeBack())
                }
        }
        .environment(\.zoom, zoom)
        .opacity(on ? 1 : 0)
        .offset(x: on || still ? 0 : all.firstIndex(of: tab)! < all.firstIndex(of: shell.tab)! ? -36 : 36)
        .allowsHitTesting(on)
        .accessibilityHidden(!on || shell.nowOpen || shell.queueOpen)
    }

    @ViewBuilder private func page(_ page: Shell.Page) -> some View {
        switch page {
        // Opened from words, not from a disc, so it slides in.
        case .playlists: PlaylistsScreen()
        case .cleanup: CleanScreen().navigationTransition(.zoom(sourceID: page, in: zoom))
        case .all, .liked, .playlist: PlaylistScreen(page: page).navigationTransition(.zoom(sourceID: page, in: zoom))
        }
    }
}

/// Where the floating bar and the player above it sit.
enum Dock {
    static let side: CGFloat = 14, bar: CGFloat = 64, gap: CGFloat = 8
    /// Space under the bar.
    static func foot(_ safe: CGFloat) -> CGFloat { max(safe - 12, 14) }
    /// From the bottom of the screen to the top of the bar.
    static func top(_ foot: CGFloat) -> CGFloat { bar + foot }
}

/// Lists fade to white behind the floating bar, so no words are cut in half around it.
struct DockFade: View {
    let height: CGFloat
    var body: some View {
        LinearGradient(stops: [.init(color: .white.opacity(0), location: 0), .init(color: .white, location: 0.55)], startPoint: .top, endPoint: .bottom)
            .frame(height: height).allowsHitTesting(false)
    }
}

struct TabBar: View {
    @Environment(Shell.self) private var shell

    var body: some View {
        HStack {
            ForEach(Shell.Tab.allCases, id: \.self) { t in
                let on = t == shell.tab
                let (name, icon) = look(t)
                Button { shell.go(t) } label: {
                    VStack(spacing: 5) {
                        Swap(on: icon + "-on", off: icon, isOn: on, size: 25)
                        Text(name).font(.inter(11, .semibold))
                    }
                    .foregroundStyle(on ? Color.ink : .grey)
                    .frame(width: 72, height: 52)
                }
                .buttonStyle(Press())
                .accessibilityAddTraits(on ? .isSelected : [])
                if t != .receive { Spacer(minLength: 0) }
            }
        }
        .dynamicTypeSize(.large)
        .padding(.horizontal, 16)
        .frame(height: Dock.bar)
        .plate(Squircle(pill: Dock.bar), .white, .tab)
    }

    private func look(_ t: Shell.Tab) -> (String, String) {
        switch t {
        case .home: ("Home", "home")
        case .search: ("Search", "search")
        case .library: ("Library", "lib")
        case .receive: ("Receive", "recv")
        }
    }
}

/// The dark player floating above the tab bar. Anywhere that is not a button opens Now Playing.
struct MiniPlayer: View {
    static let height: CGFloat = 118
    static let corner: CGFloat = 36
    /// Without its dark card, for the way up to Now Playing.
    var bare = false
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        if let song = player.song {
            ZStack(alignment: .top) {
                Button { shell.showNow(true) } label: { Color.clear.contentShape(.rect) }
                    .buttonStyle(Steady())
                    .accessibilityLabel("Open Now Playing: \(song.title) by \(song.artist)")
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        ZStack(alignment: .leading) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title).font(.inter(16, .semibold)).foregroundStyle(.white)
                                Text(song.artist).font(.inter(13)).foregroundStyle(Color.mist)
                            }
                            .lineLimit(1)
                            .id(song.id).transition(Passing())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .allowsHitTesting(false).accessibilityHidden(true)
                        Bars().foregroundStyle(.white).allowsHitTesting(false).accessibilityHidden(true)
                        HeartButton(song: song, on: .white, off: .white, size: 22)
                    }
                    .padding(.leading, 12)
                    HStack(spacing: 0) {
                        ShuffleButton(on: .white, off: .dim, size: 21)
                        Spacer(minLength: 0)
                        SkipButton(forward: false, size: 23)
                        Spacer(minLength: 0)
                        PlayButton(size: 23, side: 46, icon: .ink, plate: .white)
                        Spacer(minLength: 0)
                        SkipButton(forward: true, size: 23)
                        Spacer(minLength: 0)
                        RepeatButton(on: .white, off: .dim, size: 21)
                    }
                    .foregroundStyle(.white)
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(.top, 11).padding(.horizontal, 12)
            }
            .animation(.smooth(duration: 0.32), value: song.id)
            .frame(height: Self.height)
            .background { if !bare { Color.clear.plate(Squircle(Self.corner), .ink, .card) } }
        }
    }
}
