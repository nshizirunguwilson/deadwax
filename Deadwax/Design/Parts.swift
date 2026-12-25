import SwiftUI

struct Cover: View {
    let song: UUID?
    let size: CGFloat
    let radius: CGFloat
    var lift: Lift?

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 160
        return c
    }()

    /// Goes up when a picture on disk was replaced, so covers on screen look again.
    @Observable fileprivate final class Changes { var count = 0 }
    fileprivate static let changes = Changes()
    static func changed(_ song: UUID) {
        for kind in ["s", "l"] { cache.removeObject(forKey: (song.uuidString + kind) as NSString) }
        changes.count += 1
    }

    private var image: UIImage? {
        _ = Self.changes.count
        guard let song else { return nil }
        let small = size < 110
        let key = (song.uuidString + (small ? "s" : "l")) as NSString
        if let hit = Self.cache.object(forKey: key) { return hit }
        guard let image = UIImage(contentsOfFile: Shelf.cover(song, small: small).path)?.preparingForDisplay() else { return nil }
        Self.cache.setObject(image, forKey: key)
        return image
    }

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Color.light.overlay { Icon("lib", size * 0.34).foregroundStyle(Color.grey) } }
        }
        .frame(width: size, height: size)
        .clipShape(Squircle(radius))
        .background { if let lift { Color.clear.plate(Squircle(radius).smaller, .ink, lift) } }
        .accessibilityHidden(true)
    }
}

/// The disc of the song that is playing or previewed. It turns around its own hole, and runs out gently on pause.
struct SpinningCover: View {
    let song: Song
    let size: CGFloat
    let radius: CGFloat
    var lift: Lift?
    /// Nil follows the player.
    var turning: Bool?
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var turned = 0.0
    @State private var since: Date?
    /// Degrees a second: one turn in eight seconds.
    private let speed = 45.0

    var body: some View {
        let hole = RingCover.hole(song.loudness), on = (turning ?? player.playing) && !still
        TimelineView(.animation(paused: since == nil)) { t in
            Cover(song: song.id, size: size, radius: 0)
                .rotationEffect(.degrees(turned + spun(t.date)), anchor: UnitPoint(x: hole.x, y: hole.y))
        }
        .frame(width: size, height: size)
        .background(Color.ink)
        .clipShape(Squircle(radius))
        .background { if let lift { Color.clear.plate(Squircle(radius).smaller, .ink, lift) } }
        .onChange(of: on, initial: true) {
            if on { since = .now }
            else if since != nil { withAnimation(.easeOut(duration: 0.6)) { turned += spun(.now) + speed * 0.3; since = nil } }
        }
        .accessibilityHidden(true)
    }

    private func spun(_ now: Date) -> Double { since.map { max(0, now.timeIntervalSince($0)) * speed } ?? 0 }
}

extension View {
    /// The page grows out of this cover, and shrinks back into it.
    func opens(_ page: Shell.Page) -> some View { modifier(Opens(page: page)) }
}

private struct Opens: ViewModifier {
    let page: Shell.Page
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View {
        if let zoom { content.matchedTransitionSource(id: page, in: zoom) { $0.clipShape(.rect(cornerRadius: 16, style: .continuous)) } } else { content }
    }
}

/// Title above artist and length, as in every list.
struct SongWords: View {
    let song: Song
    var detail: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(song.title).font(.inter(15.5, .semibold)).foregroundStyle(Color.ink)
            Text(detail ?? "\(song.artist)  \u{2022}  \(Clock.short(song.duration))").font(.inter(14)).foregroundStyle(Color.grey)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SongRow: View {
    let song: Song
    var playlist: UUID?
    let play: () -> Void
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 14) {
            Button(action: play) {
                HStack(spacing: 14) {
                    Cover(song: song.id, size: 48, radius: 21, lift: .thumb)
                    SongWords(song: song)
                    if player.song?.id == song.id { Bars().foregroundStyle(Color.ink).transition(.scale(0.4).combined(with: .opacity)) }
                }
                .animation(.smooth(duration: 0.25), value: player.song?.id == song.id)
            }
            .buttonStyle(Press())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(song.title), \(song.artist)")
            .accessibilityAddTraits(.isButton)
            SongMenu(song: song, playlist: playlist)
        }
        .padding(.leading, 22)
        .padding(.trailing, 14)
        .frame(minHeight: 66)
    }
}

/// Five bars that follow the song: bass on the left, treble on the right.
struct Bars: View {
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    private static let rest: [Double] = [0.2, 0.55, 0.35, 0.7, 0.3]
    var body: some View {
        let on = player.playing && !still
        TimelineView(.animation(paused: !on)) { _ in
            let now = on ? player.levels ?? Self.rest : Self.rest
            HStack(alignment: .bottom, spacing: 2.4) {
                ForEach(0..<Beat.bars, id: \.self) { i in Capsule().frame(width: 1.8, height: 3 + 15 * now[i]) }
            }
            .frame(width: 24, height: 20, alignment: .bottom)
        }
        .animation(.easeOut(duration: 0.3), value: on)
        .accessibilityElement()
        .accessibilityLabel(player.playing ? "Playing" : "Paused")
    }
}

struct SongMenu: View {
    let song: Song
    var playlist: UUID?
    var color = Color.grey
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        Menu { SongActions(song: song, playlist: playlist) } label: {
            Icon("dots").foregroundStyle(color).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("More for \(song.title)")
    }
}

struct SongActions: View {
    let song: Song
    var playlist: UUID?
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        Section {
            Button("Play next") { player.arrange { $0.playNext([song.id]) }; shell.say("Plays next") }
            Button("Add to queue") { player.arrange { $0.enqueue([song.id]) }; shell.say("Added to the queue") }
            Button("Place in queue") { shell.place(song.id) }
        }
        SongKeeping(song: song, playlist: playlist)
        Section { Button("Delete from iPhone", role: .destructive) { shell.deleting = song } }
    }
}

/// Like, playlists and details. The same in every song menu.
struct SongKeeping: View {
    let song: Song
    var playlist: UUID?
    @Environment(Library.self) private var library
    @Environment(Shell.self) private var shell

    var body: some View {
        Section {
            Button(song.liked ? "Unlike" : "Like") { Buzz.firm.play(); library.update(song.id) { $0.liked.toggle() } }
            Menu("Add to playlist") {
                Button("New playlist") { shell.sheet = .newPlaylist([song.id]) }
                ForEach(library.handmade) { c in
                    Button(c.name) { library.put([song.id], in: c.id); shell.say("In \(c.name)") }
                }
            }
            if let playlist {
                Button("Remove from this playlist") { Buzz.tap.play(); library.change(playlist) { $0.songs.removeAll { $0 == song.id } } }
            }
            Button("Edit details") { shell.sheet = .edit(song.id) }
        }
    }
}

struct ScreenHead<Left: View, Right: View>: View {
    let title: String
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right
    var body: some View {
        HStack { left.frame(width: 44); Spacer(); right.frame(width: 44) }
            .overlay { Text(title).font(.inter(17, .semibold)).tracking(-0.17).accessibilityAddTraits(.isHeader) }
            .padding(.horizontal, 12)
            .frame(height: 52)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.inter(20, .bold)).tracking(-0.4).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
    }
}

struct SearchField: View {
    let hint: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 10) {
            Icon("search", 20).foregroundStyle(Color.grey)
            TextField(hint, text: $text, prompt: Text(hint).foregroundStyle(Color.grey))
                .font(.inter(16)).autocorrectionDisabled().submitLabel(.search)
            if !text.isEmpty { IconButton("x", "Clear search", size: 18) { text = "" }.padding(.trailing, -12) }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .plate(Squircle(21), .light)
    }
}

struct Quiet: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.inter(15)).lineSpacing(4).multilineTextAlignment(.center).foregroundStyle(Color.grey)
            .frame(maxWidth: .infinity).padding(.horizontal, 48).padding(.top, 40)
    }
}

/// Keeps the swipe from the left edge working although the system bar is hidden.
struct SwipeBack: UIViewControllerRepresentable {
    final class Host: UIViewController, UIGestureRecognizerDelegate {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (navigationController?.viewControllers.count ?? 0) > 1 }
    }
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ vc: Host, context: Context) {}
}
