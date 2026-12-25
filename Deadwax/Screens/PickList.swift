import SwiftUI

/// A filled square with a check when it is on.
struct Tick: View {
    let on: Bool
    var body: some View {
        ZStack {
            Squircle(9).fill(on ? Color.ink : .clear)
            Squircle(9).stroke(on ? Color.ink : .faint, lineWidth: 1.6)
            Icon("check", 16).foregroundStyle(.white).scaleEffect(on ? 1 : 0.4).opacity(on ? 1 : 0)
        }
        .frame(width: 24, height: 24)
        .animation(.snappy(duration: 0.2), value: on)
        .accessibilityHidden(true)
    }
}

/// A playlist while you change it: tap songs to choose them, drag a grip to move one.
struct PickList: View {
    let songs: [Song]
    /// Set when songs can be moved and taken out.
    let playlist: UUID?
    let sorted: Bool
    let unsort: () -> Void
    @Environment(Library.self) private var library
    @Environment(Shell.self) private var shell

    private let tall: CGFloat = 66
    @State private var held: Song?
    @State private var from = 0
    @State private var finger: CGFloat = 0
    @State private var grab: CGFloat = 0
    @State private var scroll = ScrollPosition()
    @State private var offset: CGFloat = 0
    /// How far the list can scroll.
    @State private var most: CGFloat = 0
    @State private var view: CGFloat = 0
    @State private var creeping: Task<Void, Never>?
    @State private var ticks = 0

    private var chosen: Set<UUID> { shell.picking?.chosen ?? [] }
    private var movable: Bool { playlist != nil && !sorted && songs.count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            head
            note
            list
        }
        .sensoryFeedback(.selection, trigger: ticks)
        .accessibilityAction(.escape, close)
        .onDisappear { creeping?.cancel() }
    }

    private func close() {
        Buzz.soft.play()
        withAnimation(.smooth(duration: 0.3)) { shell.picking = nil }
    }

    private var head: some View {
        let all = !songs.isEmpty && chosen.count == songs.count
        return HStack {
            word(all ? "Select none" : "Select all") { Buzz.tick.play(); shell.picking?.chosen = all ? [] : Set(songs.map(\.id)) }
                .disabled(songs.isEmpty)
            Spacer()
            word("Done", close)
        }
        .overlay {
            Text(chosen.isEmpty ? "Choose songs" : "\(chosen.count) chosen").font(.inter(17, .semibold)).tracking(-0.17)
                .contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: chosen.count)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 22).frame(height: 52)
    }

    private func word(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(name, action: act).font(.inter(15, .semibold)).fixedSize().frame(minHeight: 44).buttonStyle(Press())
    }

    @ViewBuilder private var note: some View {
        let undo = shell.picking?.undo
        if playlist != nil || undo != nil {
            HStack {
                Text(playlist == nil ? "" : sorted ? "To move songs, go back to your own order." : movable ? "Drag a grip to move a song." : "")
                    .font(.inter(13)).foregroundStyle(Color.grey).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 12)
                if let undo {
                    small("Undo") { Buzz.tap.play(); withAnimation(.smooth(duration: 0.25)) { undo(); shell.picking?.undo = nil } }
                } else if sorted { small("My order", unsort) }
            }
            .padding(.horizontal, 22).frame(height: 44)
        }
    }

    private func small(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(name, action: act).font(.inter(14, .semibold)).fixedSize().frame(minHeight: 44).buttonStyle(Press())
    }

    // MARK: The list

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if songs.isEmpty { Quiet("Nothing left in here.") }
                ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                    row(song, i)
                        .offset(y: slide(i))
                        .animation(.smooth(duration: 0.18), value: target)
                        .opacity(held?.id == song.id ? 0 : 1)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: [CGFloat].self) {
            [$0.contentOffset.y + $0.contentInsets.top, $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom - $0.containerSize.height]
        } action: { _, now in offset = now[0]; most = max(0, now[1]) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { view = $0 }
        .overlay(alignment: .top) {
            if let held {
                face(held).plate(Squircle(29), .white, .held).padding(.horizontal, 8)
                    .scaleEffect(1.02).offset(y: heldTop - offset).allowsHitTesting(false)
            }
        }
        .clipped()
        .gesture(GripDrag(canStart: { p, width in movable && p.x > width - 60 && index(at: p.y) != nil },
                          began: lift, moved: { finger = $0 }, ended: drop))
        .onChange(of: target) { if held != nil { ticks += 1 } }
    }

    private func row(_ song: Song, _ i: Int) -> some View {
        let on = chosen.contains(song.id)
        return HStack(spacing: 0) {
            Button {
                Buzz.tick.play()
                if on { shell.picking?.chosen.remove(song.id) } else { shell.picking?.chosen.insert(song.id) }
            } label: { words(song, on) }
                .buttonStyle(Press())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(song.title), \(song.artist)")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            if movable {
                Icon("grip", 22).frame(width: 44, height: 44)
                    .accessibilityElement()
                    .accessibilityLabel("Move \(song.title), number \(i + 1)")
                    .accessibilityAdjustableAction { settle(song.id, to: min(max(i + ($0 == .increment ? -1 : 1), 0), songs.count - 1)) }
            }
        }
        .padding(.leading, 22).padding(.trailing, movable ? 10 : 22)
        .frame(height: tall)
    }

    private func words(_ song: Song, _ on: Bool) -> some View {
        HStack(spacing: 14) {
            Tick(on: on)
            Cover(song: song.id, size: 48, radius: 21, lift: .thumb)
            SongWords(song: song)
        }
    }

    /// The row as it looks while it is held.
    private func face(_ song: Song) -> some View {
        HStack(spacing: 0) {
            words(song, chosen.contains(song.id))
            Icon("grip", 22).frame(width: 44)
        }
        .padding(.leading, 14).padding(.trailing, 2).frame(height: tall)
    }

    // MARK: Dragging

    private var heldTop: CGFloat { min(max(offset + finger - grab, -8), CGFloat(max(songs.count - 1, 0)) * tall + 8) }
    private var target: Int {
        guard held != nil else { return -1 }
        return min(max(Int((heldTop / tall).rounded()), 0), max(songs.count - 1, 0))
    }

    private func slide(_ i: Int) -> CGFloat {
        guard held != nil else { return 0 }
        // The hidden row waits where the song will land.
        if i == from { return CGFloat(target - from) * tall }
        if i > from, i <= target { return -tall }
        if i < from, i >= target { return tall }
        return 0
    }

    private func index(at y: CGFloat) -> Int? {
        let i = Int(((y + offset) / tall).rounded(.down))
        return songs.indices.contains(i) ? i : nil
    }

    private func settle(_ song: UUID, to: Int) {
        guard let playlist, let was = library.playlist(playlist)?.songs else { return }
        library.move(song, to: to, in: playlist)
        shell.picking?.undo = { [library] in library.change(playlist) { $0.songs = was } }
    }

    private func lift(_ y: CGFloat) {
        guard let i = index(at: y) else { return }
        from = i
        finger = y
        grab = min(max(y + offset - CGFloat(i) * tall, 0), tall)
        held = songs[i]
        Buzz.firm.play()
        creeping = Task {
            // Scroll by itself while the song is held near the top, or near the bar at the bottom.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let floor = view - 230
                let push = finger < 50 ? finger - 50 : finger > floor ? finger - floor : 0
                guard push != 0 else { continue }
                let to = min(max(offset + min(max(push / 6, -14), 14), 0), most)
                if abs(to - offset) > 0.1 { scroll.scrollTo(y: to) }
            }
        }
    }

    private func drop(_ done: Bool) {
        creeping?.cancel()
        guard let held else { return }
        let to = target
        self.held = nil
        Buzz.tap.play()
        if done, to != from, songs.indices.contains(from), songs[from].id == held.id { settle(held.id, to: to) }
    }
}

/// What to do with the chosen songs. Sits where the mini player was.
struct PickBar: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        let picking = shell.picking, ids = picking?.inOrder ?? []
        HStack(spacing: 0) {
            act("upnext", "Play next") { player.arrange { $0.playNext(ids) }; done("\(Clock.count(ids.count)) \(ids.count == 1 ? "plays" : "play") next") }
            act("queue", "Queue") { player.arrange { $0.enqueue(ids) }; done("\(Clock.count(ids.count)) added to the queue") }
            Menu {
                Button("New playlist") { shell.sheet = .newPlaylist(ids) }
                ForEach(library.handmade.filter { $0.id != picking?.playlist }) { c in
                    Button(c.name) {
                        let new = library.put(ids, in: c.id)
                        done(new == 0 ? "Already in \(c.name)" : "\(Clock.count(new)) added to \(c.name)")
                    }
                }
            } label: { look("save", "Playlist") }
                .accessibilityLabel("Add to playlist")
            if let id = picking?.playlist { act("minus", "Remove") { remove(ids, from: id) } }
            if picking?.liked == true { act("heart", "Unlike") { unlike(Set(ids)) } }
        }
        .foregroundStyle(.white)
        .disabled(ids.isEmpty).opacity(ids.isEmpty ? 0.4 : 1)
        .animation(.smooth(duration: 0.2), value: ids.isEmpty)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 10).frame(height: 84)
        .plate(Squircle(MiniPlayer.corner), .ink, .card)
    }

    private func look(_ icon: String, _ name: String) -> some View {
        VStack(spacing: 7) {
            Icon(icon, 24)
            Text(name).font(.inter(12, .semibold)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 64).contentShape(.rect)
    }

    private func act(_ icon: String, _ name: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { look(icon, name) }.buttonStyle(Press())
    }

    private func done(_ text: String) {
        shell.say(text)
        withAnimation(.smooth(duration: 0.3)) { shell.picking = nil }
    }

    private func remove(_ ids: [UUID], from playlist: UUID) {
        guard let was = library.playlist(playlist)?.songs else { return }
        let gone = Set(ids)
        Buzz.firm.play()
        withAnimation(.smooth(duration: 0.3)) { library.change(playlist) { $0.songs.removeAll(where: gone.contains) } }
        shell.picking?.undo = { [library] in library.change(playlist) { $0.songs = was } }
    }

    private func unlike(_ ids: Set<UUID>) {
        Buzz.firm.play()
        withAnimation(.smooth(duration: 0.3)) { library.like(ids, false) }
        shell.picking?.undo = { [library] in library.like(ids, true) }
    }
}
