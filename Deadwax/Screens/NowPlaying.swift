import SwiftUI

struct NowPlaying: View {
    let foot: CGFloat
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell
    @Environment(\.rise) private var rise
    @State private var pull: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            // Leave room for the words and controls on small phones.
            let side = min(286, g.size.width - 80, max(150, g.size.height - Dock.top(foot) - 420))
            let mini = g.size.height - Dock.top(foot) - Dock.gap - MiniPlayer.height
            ZStack(alignment: .top) {
                // Starts as the mini player's dark card, then grows and turns white.
                Squircle(MiniPlayer.corner * (1 - rise)).fill(.white)
                    .overlay { Squircle(MiniPlayer.corner * (1 - rise)).fill(Color.ink).opacity(leaving) }
                    .padding(.top, mini + (-g.safeAreaInsets.top - mini) * rise)
                    .padding(.horizontal, Dock.side * max(0, 1 - rise / 0.6))
                    .padding(.bottom, (Dock.top(foot) + Dock.gap) * (1 - rise))
                // The mini player fades out while it is carried up.
                MiniPlayer(bare: true).padding(.horizontal, Dock.side).offset(y: mini * (1 - rise)).opacity(leaving).allowsHitTesting(false).accessibilityHidden(true)
                VStack(spacing: 0) {
                    ScreenHead(title: title) { IconButton("down", "Close player", buzz: nil, action: close) } right: {
                        IconButton("queue", "Open queue", buzz: nil) { shell.showQueue(true) }
                    }
                    .opacity(coming).offset(y: mini * (1 - rise))
                    if let song = player.song {
                        cover(song, side: side, from: mini + MiniPlayer.height / 2 - (66 + side / 2))
                            .padding(.top, 14)
                        VStack(spacing: 0) {
                            words(song).padding(.top, 36)
                            Wave(song: song).padding(.horizontal, 24).padding(.top, song.note.isEmpty ? 30 : 14)
                            controls.padding(.top, 12)
                        }
                        .opacity(coming).offset(y: 70 * (1 - rise))
                    } else {
                        Quiet("Nothing is playing. Pick a song and it shows up here.").opacity(coming)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .offset(y: pull * rise)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
    }

    /// The mini player is gone early on the way, and the big screen's words come late, so the two never mix.
    private var leaving: CGFloat { max(0, 1 - rise / 0.35) }
    private var coming: CGFloat { max(0, (rise - 0.5) / 0.5) }

    /// Grows up out of the mini player's card.
    private func cover(_ song: Song, side: CGFloat, from: CGFloat) -> some View {
        ZStack {
            SpinningCover(song: song, size: side, radius: 48, lift: .big)
                .id(song.id).transition(Passing(by: 70))
        }
        .animation(.smooth(duration: 0.36), value: song.id)
        .scaleEffect(player.playing || rise < 1 ? 1 : 0.92)
        .animation(.spring(duration: 0.45, bounce: 0.25), value: player.playing)
        .scaleEffect(0.4 + 0.6 * rise)
        .opacity(min(1, max(0, (rise - 0.35) / 0.25)))
        .offset(y: from * (1 - rise))
        .gesture(DragGesture(coordinateSpace: .global).onChanged { pull = max(0, $0.translation.height) }.onEnded { d in
            if d.translation.height > 110 || d.predictedEndTranslation.height > 260 { close() }
            else { withAnimation(.smooth(duration: 0.25)) { pull = 0 } }
        })
    }

    private var title: String {
        switch player.sleep {
        case .off: "Now Playing"
        case .endOfSong: "Stops after this song"
        case .at(let end): "Stops at " + end.formatted(date: .omitted, time: .shortened)
        }
    }

    private func close() { shell.showNow(false) }

    private func words(_ song: Song) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                HeartButton(song: song, on: .ink, off: .grey)
                ZStack {
                    Text(song.title).font(.inter(30, .bold)).tracking(-0.75).lineLimit(1).minimumScaleFactor(0.6)
                        .id(song.id).transition(Passing())
                }
                .frame(maxWidth: .infinity)
                Menu {
                    sleepMenu
                    Button("Between songs") { shell.sheet = .between }
                    SongActions(song: song)
                } label: { Icon("dots").foregroundStyle(Color.grey).frame(width: 44, height: 44).contentShape(.rect) }
                    .accessibilityLabel("More for \(song.title)")
            }
            .padding(.horizontal, 14)
            ZStack {
                Text(song.artist).font(.inter(18)).foregroundStyle(Color.grey).lineLimit(1).id(song.id).transition(Passing())
            }
            .padding(.horizontal, 24)
            if !song.note.isEmpty {
                Text(song.note).font(.inter(13)).foregroundStyle(Color.grey).lineLimit(1).padding(.horizontal, 24).padding(.top, 6)
                    .accessibilityLabel("Scratched note: \(song.note)")
            }
        }
        .animation(.smooth(duration: 0.32), value: song.id)
    }

    private var sleepMenu: some View {
        Menu("Sleep timer") {
            if player.sleep != .off { Button("Turn off") { player.setSleep(.off); shell.say("Sleep timer off", .tick) } }
            ForEach([15, 30, 45, 60], id: \.self) { m in
                Button("\(m) minutes") { player.setSleep(.at(Date().addingTimeInterval(Double(m) * 60))); shell.say("Stops in \(m) minutes", .tick) }
            }
            Button("End of this song") { player.setSleep(.endOfSong); shell.say("Stops after this song", .tick) }
        }
    }

    private var controls: some View {
        HStack {
            ShuffleButton(on: .ink, off: .grey)
            Spacer()
            SkipButton(forward: false, size: 26)
            Spacer()
            PlayButton(size: 28, side: 76, icon: .white, plate: .ink, lift: .card)
            Spacer()
            SkipButton(forward: true, size: 26)
            Spacer()
            RepeatButton(on: .ink, off: .grey)
        }
        .padding(.horizontal, 14)
    }
}

/// The song's real loudness. Drag along it to move through the song.
private struct Wave: View {
    let song: Song
    @Environment(Player.self) private var player
    @State private var finger: Double?

    var body: some View {
        let now = finger ?? player.time
        let part = song.duration > 0 ? now / song.duration : 0
        let bars = Loudness.bars(song.loudness, count: 74)
        VStack(spacing: 8) {
            GeometryReader { g in
                Canvas { c, size in
                    let step = (size.width - 2.4) / 73
                    for (i, v) in bars.enumerated() {
                        let h = max(4, v * 50)
                        c.fill(Path(roundedRect: CGRect(x: Double(i) * step, y: (size.height - h) / 2, width: 2.4, height: h), cornerRadius: 1.2),
                               with: .color(Double(i) / 74 <= part ? .ink : .faint))
                    }
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { finger = min(1, max(0, $0.location.x / g.size.width)) * song.duration }
                    .onEnded { _ in if let finger { player.seek(finger); Buzz.tap.play() }; finger = nil })
            }
            .frame(height: 50)
            .scaleEffect(y: finger == nil ? 1 : 1.12).animation(.snappy(duration: 0.2), value: finger == nil)
            // One tick for each bar the finger passes.
            .onChange(of: finger.map { Int($0 / max(song.duration, 1) * 74) }) { _, bar in if bar != nil { Buzz.tick.play() } }
            HStack {
                Text(Clock.short(now))
                Spacer()
                Text(Clock.short(song.duration)).foregroundStyle(Color.grey)
            }
            .font(.inter(13)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position in song")
        .accessibilityValue("\(Clock.short(now)) of \(Clock.short(song.duration))")
        .accessibilityAdjustableAction { player.seek(player.time + ($0 == .increment ? 10 : -10)) }
    }
}
