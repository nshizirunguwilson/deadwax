import SwiftUI

/// The queue in two parts: songs you added, then the rest of the list that is playing. Drag a grip to move a song, or place a song in an exact gap.
struct QueueScreen: View {
    let foot: CGFloat
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    private let tall: CGFloat = 66
    private let gapHeight: CGFloat = 44
    private let head: CGFloat = 48
    private let divider: CGFloat = 60
    @State private var held: PlayQueue.Slot?
    @State private var from = 0
    @State private var finger: CGFloat = 0
    @State private var grab: CGFloat = 0
    @State private var scroll = ScrollPosition()
    @State private var offset: CGFloat = 0
    @State private var view: CGFloat = 0
    /// Which 300 points of the list are at the top, so rows are only chosen again now and then.
    @State private var page = 0
    @State private var creeping: Task<Void, Never>?
    @State private var ticks = 0

    private var next: [PlayQueue.Slot] { player.queue.next }
    private var placing: Bool { shell.placing != nil }

    /// Everything in the list from top to bottom. The heading of the second part is a line too,
    /// so a held song can pass it and change parts.
    private enum Line: Identifiable {
        case song(PlayQueue.Slot, Int), heading
        var id: UUID? { if case .song(let s, _) = self { s.id } else { nil } }
    }
    private var lines: [Line] {
        var all = next.enumerated().map { Line.song($1, $0) }
        if let border { all.insert(.heading, at: border) }
        return all
    }
    private var shown: [(at: Int, line: Line)] {
        let from = CGFloat(page) * 300 - 500, to = CGFloat(page + 1) * 300 + view + 500
        return lines.enumerated().filter { let y = start($0.offset); return y > from && y < to }.map { (at: $0.offset, line: $0.element) }
    }
    /// Where the heading of the second part is. Nil when everything left was queued by hand.
    private var border: Int? { let q = player.queue.queued; return q < next.count ? q : nil }
    private var lineCount: Int { next.count + (border == nil ? 0 : 1) }
    private var headHeight: CGFloat { player.queue.queued > 0 || placing ? head : 0 }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHead(title: "Queue") { IconButton("down", "Close queue", buzz: nil, action: close) } right: {
                IconButton("plus", "Add a song to the queue") { shell.sheet = .pickForQueue }
            }
            if let song = player.song { playing(song) }
            title
            list
        }
        .background(.white)
        .overlay(alignment: .bottom) { DockFade(height: Dock.top(foot) + (placing ? 150 : 24)) }
        .overlay(alignment: .bottom) { if let id = shell.placing, let song = library.song(id) { placingBar(song) } }
        .sensoryFeedback(.selection, trigger: ticks)
        .accessibilityAction(.escape, close)
        .onDisappear { creeping?.cancel() }
    }

    private func close() { shell.showQueue(false) }

    private func playing(_ song: Song) -> some View {
        HStack(spacing: 8) {
            ZStack { SpinningCover(song: song, size: 104, radius: 0).id(song.id).transition(.opacity) }
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    ZStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(song.title).font(.inter(17, .semibold)).foregroundStyle(.white)
                            Text(song.artist).font(.inter(13)).foregroundStyle(Color.mist)
                        }
                        .lineLimit(1).id(song.id).transition(Passing())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    // Centred over the Next button.
                    Bars().foregroundStyle(.white).padding(.trailing, 10)
                }
                HStack(spacing: 0) {
                    SkipButton(forward: false, size: 23).padding(.leading, -11)
                    Spacer(minLength: 0)
                    PlayButton(size: 22, side: 44, icon: .ink, plate: .white)
                    Spacer(minLength: 0)
                    SkipButton(forward: true, size: 23)
                }
                .foregroundStyle(.white)
            }
        }
        .animation(.smooth(duration: 0.32), value: song.id)
        .padding(.leading, 8).padding(.trailing, 14)
        .frame(height: 122)
        .clipShape(Squircle(MiniPlayer.corner))
        .plate(Squircle(MiniPlayer.corner), .ink, .card)
        .padding(.horizontal, Dock.side).padding(.top, 8)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var title: some View {
        let undo = player.queue.undoable != nil
        if undo || !next.isEmpty {
            HStack(spacing: 18) {
                Text("\(Clock.count(next.count)) \u{2022} \(Clock.long(library.songs(next.map(\.song)).reduce(0) { $0 + $1.duration }))")
                    .font(.inter(13)).foregroundStyle(Color.grey).lineLimit(1)
                Spacer(minLength: 0)
                if undo { small("Undo") { withAnimation(.smooth(duration: 0.25)) { player.arrange { $0.undo() } } } }
                if !next.isEmpty { small("Save as playlist") { shell.sheet = .saveQueue } }
            }
            .padding(EdgeInsets(top: 10, leading: 22, bottom: 0, trailing: 22))
        }
    }

    private func small(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(name) { Buzz.tap.play(); act() }.font(.inter(14, .semibold)).fixedSize().frame(minHeight: 44).buttonStyle(Press())
    }

    private var ownHeading: some View {
        HStack {
            SectionTitle("Next in queue")
            Spacer()
            if player.queue.queued > 0, !placing {
                small("Clear queue") { withAnimation(.smooth(duration: 0.25)) { player.arrange { $0.clear() } } }
            }
        }
        .padding(.horizontal, 22).frame(height: head)
        .frame(height: headHeight, alignment: .top).clipped()
        .opacity(headHeight > 0 ? 1 : 0).accessibilityHidden(headHeight == 0)
        .animation(.smooth(duration: 0.25), value: headHeight)
    }

    private var listHeading: some View {
        SectionTitle(player.queue.source.map { "Next from: \($0)" } ?? "Next up")
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22).padding(.bottom, 10).frame(height: divider, alignment: .bottom)
    }

    // MARK: The list

    private var list: some View {
        ScrollView {
            // Every height is known, so rows are put at exact places and only the ones near the screen exist.
            ZStack(alignment: .top) {
                if next.isEmpty, !placing {
                    Quiet(player.song == nil ? "The queue is empty. Tap + to start with a song." : "Nothing after this one. Tap + to add a song.")
                }
                ownHeading
                ForEach(shown, id: \.line.id) { at, line in
                    VStack(spacing: 0) {
                        switch line {
                        case .heading:
                            if placing { gap(at, "Place at the end of your queue") }
                            listHeading
                        case .song(let slot, let i):
                            if placing, slot.queued { gap(i, "Place before \(library.song(slot.song)?.title ?? "this song")") }
                            row(slot, at: at, number: i + 1)
                            if placing, !slot.queued { gap(i + 1, "Place after \(library.song(slot.song)?.title ?? "this song")") }
                        }
                    }
                    .offset(y: start(at) + slide(at))
                    .animation(.smooth(duration: 0.18), value: target)
                    .opacity(held != nil && held?.id == line.id ? 0 : 1)
                }
                if placing, border == nil { gap(next.count, "Place at the end of your queue").offset(y: start(lineCount)) }
            }
            .frame(height: max(160, start(lineCount) + (placing && border == nil ? gapHeight : 0)), alignment: .top)
            .transaction(value: placing) { $0.animation = nil }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, Dock.top(foot) + (placing ? 104 : 20), for: .scrollContent)
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            offset = y
            let now = Int(max(0, y) / 300)
            if now != page { page = now }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { view = $0 }
        .overlay(alignment: .top) {
            if let held, let song = library.song(held.song) {
                face(song).plate(Squircle(29), .white, .held).padding(.horizontal, 8)
                    .scaleEffect(1.02).offset(y: heldTop - offset).allowsHitTesting(false)
            }
        }
        .clipped()
        .gesture(GripDrag(canStart: { p, width in !placing && p.x > width - 60 && index(at: p.y) != nil },
                          began: lift, moved: { finger = $0 }, ended: drop))
        .onChange(of: placing) { _, on in
            // Rows grow while placing. Keep the same songs in view.
            guard offset > 1 else { return }
            let was = on ? top : placingTop, now = on ? placingTop : top
            let line = (0..<lineCount).last { was($0) <= offset } ?? 0
            scroll.scrollTo(y: max(0, now(line) + offset - was(line)))
        }
        .onChange(of: target) { if held != nil { ticks += 1 } }
    }

    private func row(_ slot: PlayQueue.Slot, at line: Int, number: Int) -> some View {
        Group {
            if let song = library.song(slot.song) {
                HStack(spacing: 0) {
                    Button { Buzz.firm.play(); withAnimation(.smooth(duration: 0.3)) { player.jump(to: slot.id) } } label: {
                        HStack(spacing: 14) {
                            Cover(song: song.id, size: 48, radius: 21, lift: .thumb)
                            SongWords(song: song)
                        }
                    }
                    .buttonStyle(Press())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(song.title), \(song.artist)")
                    .accessibilityHint("Plays now")
                    .accessibilityAddTraits(.isButton)
                    menu(slot, song)
                    Icon("grip", 22).frame(width: 44, height: 44)
                        .accessibilityElement()
                        .accessibilityLabel("Move \(song.title), number \(number)")
                        .accessibilityAdjustableAction { settle(slot.id, from: line, to: min(max(line + ($0 == .increment ? -1 : 1), 0), lineCount - 1)) }
                }
                .padding(.leading, 22).padding(.trailing, 10)
                .frame(height: tall)
            }
        }
    }

    /// The row as it looks while it is held.
    private func face(_ song: Song) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 14) { Cover(song: song.id, size: 48, radius: 21, lift: .thumb); SongWords(song: song) }
            Icon("dots", 22).foregroundStyle(Color.grey).frame(width: 44)
            Icon("grip", 22).frame(width: 44)
        }
        .padding(.leading, 14).padding(.trailing, 2).frame(height: tall)
    }

    private func menu(_ slot: PlayQueue.Slot, _ song: Song) -> some View {
        Menu {
            Section {
                Button("Play next") { change { $0.move(slot.id, to: 0, queued: true) } }
                Button(slot.queued ? "Play last" : "Add to queue") { change { $0.move(slot.id, to: $0.queued, queued: true) } }
            }
            SongKeeping(song: song)
            Section { Button("Remove from queue", role: .destructive) { change { $0.remove(slot.id) } } }
        } label: { Icon("dots", 22).foregroundStyle(Color.grey).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel("Options for \(song.title)")
    }

    private func change(_ edit: (inout PlayQueue) -> Void) {
        Buzz.tap.play()
        withAnimation(.smooth(duration: 0.25)) { player.arrange(edit) }
    }

    private func gap(_ i: Int, _ label: String) -> some View {
        Button {
            guard let song = shell.placing else { return }
            withAnimation(.smooth(duration: 0.25)) { player.arrange { $0.place(song, at: i) }; shell.placing = nil }
            Buzz.done.play()
        } label: {
            HStack(spacing: 10) {
                Capsule().frame(height: 2)
                Text("Place here").font(.inter(13, .semibold)).fixedSize()
                Capsule().frame(height: 2)
            }
            .padding(.horizontal, 22).frame(height: gapHeight)
        }
        .buttonStyle(Press())
        .accessibilityLabel(label)
    }

    private func placingBar(_ song: Song) -> some View {
        HStack(spacing: 14) {
            Cover(song: song.id, size: 50, radius: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title).font(.inter(16, .semibold)).foregroundStyle(.white)
                Text("Choose where it goes").font(.inter(13)).foregroundStyle(Color.mist)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            IconButton("x", "Cancel", size: 22) { withAnimation(.smooth(duration: 0.25)) { shell.placing = nil } }.foregroundStyle(.white)
        }
        .padding(.leading, 16).padding(.trailing, 12)
        .frame(height: 80)
        .plate(Squircle(MiniPlayer.corner), .ink, .card)
        .padding(.horizontal, Dock.side)
        .padding(.bottom, Dock.top(foot) + Dock.gap)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Dragging

    /// Where a line starts, counted from the top of the list.
    private func top(_ line: Int) -> CGFloat {
        (player.queue.queued > 0 ? head : 0) + CGFloat(line) * tall + (border.map { line > $0 } == true ? divider - tall : 0)
    }

    /// The same while there are gaps to place a song in.
    private func placingTop(_ line: Int) -> CGFloat {
        guard let border, line > border else { return head + CGFloat(line) * (tall + gapHeight) }
        return head + CGFloat(line - 1) * (tall + gapHeight) + gapHeight + divider
    }

    /// Where a line starts right now, with or without gaps.
    private func start(_ line: Int) -> CGFloat { placing ? placingTop(line) : top(line) }

    /// Where the heading is once the held song is taken out.
    private var borderWithout: Int? { border.map { from < $0 ? $0 - 1 : $0 } }
    /// Where the held song would sit if it were dropped as line `k`.
    private func seat(_ k: Int) -> CGFloat {
        (player.queue.queued > 0 ? head : 0) + CGFloat(k) * tall + (borderWithout.map { k > $0 } == true ? divider - tall : 0)
    }

    private var heldTop: CGFloat { min(max(offset + finger - grab, seat(0) - 8), seat(max(lineCount - 1, 0)) + 8) }
    private var target: Int {
        guard held != nil, lineCount > 0 else { return -1 }
        let y = heldTop, guess = Int((y / tall).rounded())
        return (max(0, guess - 2)...max(0, guess + 2)).filter { $0 < lineCount }.min { abs(seat($0) - y) < abs(seat($1) - y) } ?? lineCount - 1
    }

    private func slide(_ line: Int) -> CGFloat {
        guard held != nil else { return 0 }
        // The hidden row waits where the song will land.
        if line == from { return seat(target) - top(from) }
        if line > from, line <= target { return -tall }
        if line < from, line >= target { return tall }
        return 0
    }

    /// The line under a finger, if it is a song.
    private func index(at y: CGFloat) -> Int? {
        let inside = y + offset
        return (0..<lineCount).first { $0 != border && inside >= top($0) && inside < top($0) + tall }
    }

    /// Puts a song down as line `to`. Above the heading it is yours, below it belongs to the list.
    private func settle(_ id: UUID, from: Int, to: Int) {
        let edge = border.map { from < $0 ? $0 - 1 : $0 }
        let own = edge.map { to <= $0 } ?? true
        player.arrange { $0.move(id, to: own ? to : to - 1, queued: own) }
    }

    private func lift(_ y: CGFloat) {
        guard let i = index(at: y), case .song(let slot, _) = lines[i] else { return }
        from = i
        finger = y
        grab = min(max(y + offset - top(i), 0), tall)
        held = slot
        Buzz.firm.play()
        creeping = Task {
            // Scroll by itself while the song is held near the top or bottom.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let floor = view - Dock.top(foot) - 70
                let push = finger < 60 ? finger - 60 : finger > floor ? finger - floor : 0
                guard push != 0 else { continue }
                let most = max(0, top(lineCount) + Dock.top(foot) + 20 - view)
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
        if done, to != from { settle(held.id, from: from, to: to) }
    }
}

/// Starts the moment a finger lands on a grip, and leaves every other touch to scrolling.
struct GripDrag: UIGestureRecognizerRepresentable {
    let canStart: (CGPoint, CGFloat) -> Bool
    let began: (CGFloat) -> Void
    let moved: (CGFloat) -> Void
    let ended: (Bool) -> Void

    final class Keeper: NSObject, UIGestureRecognizerDelegate {
        var canStart: (CGPoint, CGFloat) -> Bool = { _, _ in false }
        let converter: CoordinateSpaceConverter
        init(_ c: CoordinateSpaceConverter) { converter = c }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            canStart(converter.localLocation, g.view?.window?.bounds.width ?? 0)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Keeper { Keeper(converter) }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0
        g.allowableMovement = .greatestFiniteMagnitude
        g.delegate = context.coordinator
        context.coordinator.canStart = canStart
        return g
    }

    func updateUIGestureRecognizer(_ g: UILongPressGestureRecognizer, context: Context) { context.coordinator.canStart = canStart }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let y = context.converter.localLocation.y
        switch g.state {
        case .began: began(y)
        case .changed: moved(y)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}
