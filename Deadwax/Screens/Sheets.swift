import SwiftUI

struct SheetView: View {
    let sheet: Shell.Sheet
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Shell.self) private var shell

    var body: some View {
        Group {
            switch sheet {
            case .edit(let id): if let s = library.song(id) { EditSong(song: s) }
            case .tidy(let fix): if let s = library.song(fix.song) { EditSong(song: s, title: fix.title, artist: fix.artist) }
            case .newPlaylist(let songs):
                NamePlaylist(title: "New playlist", action: songs.isEmpty ? "Next: add songs" : "Save playlist", name: "") { name in
                    let made = library.newPlaylist(name, songs: songs)
                    if songs.isEmpty {
                        // A new empty playlist opens at once, ready to be filled.
                        shell.open(.playlist(made.id))
                        shell.sheet = .fill(made.id)
                    } else {
                        shell.say("Saved \(made.name)")
                        withAnimation(.smooth(duration: 0.3)) { shell.picking = nil }
                    }
                }
            case .saveQueue:
                NamePlaylist(title: "Save as playlist", action: "Save playlist", name: "") { name in
                    var seen = Set<UUID>()
                    let all = ([player.queue.current].compactMap { $0 } + player.queue.next).map(\.song).filter { seen.insert($0).inserted }
                    shell.say("Saved \(library.newPlaylist(name, songs: all).name)")
                }
            case .smart(let id): SmartPlaylist(playlist: id.flatMap { library.playlist($0) })
            case .rename(let id):
                NamePlaylist(title: "Rename playlist", action: "Save", name: library.playlist(id)?.name ?? "") { n in library.change(id) { $0.name = n }; Buzz.done.play() }
            case .fill(let id):
                SongPicker(title: "Add songs", close: "Done", chosen: Set(library.playlist(id)?.songs ?? [])) { song in
                    library.change(id) { c in
                        if c.songs.contains(song.id) { c.songs.removeAll { $0 == song.id } } else { c.songs.append(song.id) }
                    }
                }
            case .pickForQueue:
                SongPicker(title: "Add a song", chosen: []) { song in
                    shell.sheet = nil
                    // With nothing after the current song there is only one place to put it.
                    if player.queue.next.isEmpty { player.arrange { $0.enqueue([song.id]) } } else { shell.place(song.id) }
                }
            case .between: BetweenSongs()
            case .help: Help()
            }
        }
        .foregroundStyle(Color.ink)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .presentationCornerRadius(38)
        .presentationBackground(.white)
    }
}

/// What happens where one song ends and the next begins.
private struct BetweenSongs: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        VStack(spacing: 0) {
            SheetHead(title: "Between songs")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    choice("Skip silence", "Starts a song where its sound starts, and moves on where it ends. Your files stay whole.", $player.skipsSilence)
                    choice("Blend songs", "The last 4 seconds fade out while the next song fades in, with no silence in between. Next and Previous still change at once.", $player.blends)
                    if let s = player.song, let head = s.head, let tail = s.tail {
                        Text(about(s, head, s.duration - tail)).font(.inter(14)).lineSpacing(3).foregroundStyle(Color.grey).padding(.top, 4)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .presentationDetents([.medium, .large])
    }

    private func choice(_ name: String, _ note: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.inter(15.5, .semibold))
                Text(note).font(.inter(14)).lineSpacing(3).foregroundStyle(Color.grey)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.trailing, 10)
        }
        .tint(.ink).padding(18).plate(Squircle(26), .light)
        .onChange(of: on.wrappedValue) { Buzz.tick.play() }
    }

    private func about(_ s: Song, _ head: Double, _ rest: Double) -> String {
        func words(_ t: Double) -> String { let n = Int(t.rounded()); return n == 1 ? "1 second" : "\(n) seconds" }
        let parts = [head >= 0.5 ? "\(words(head)) at the start" : nil, rest >= 0.5 ? "\(words(rest)) at the end" : nil].compactMap { $0 }
        return parts.isEmpty ? "\u{201C}\(s.title)\u{201D} has no silence around it." : "Silence in \u{201C}\(s.title)\u{201D}: \(parts.joined(separator: ", "))."
    }
}

private struct SheetHead: View {
    let title: String
    /// A word in place of the cross.
    var close: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack {
            SectionTitle(title)
            Spacer()
            if let close {
                Button(close) { Buzz.tap.play(); dismiss() }.font(.inter(15, .semibold)).padding(.horizontal, 10).frame(minHeight: 44).buttonStyle(Press())
            } else {
                IconButton("x", "Close", size: 22) { dismiss() }
            }
        }
        .padding(EdgeInsets(top: 16, leading: 22, bottom: 6, trailing: 12))
    }
}

private struct Entry: View {
    let label: String
    @Binding var text: String
    var hint = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.inter(13, .medium)).foregroundStyle(Color.grey)
            TextField(label, text: $text, prompt: Text(hint).foregroundStyle(Color.grey)).font(.inter(16)).padding(.horizontal, 16).frame(height: 50).plate(Squircle(21), .light)
        }
    }
}

private struct EditSong: View {
    let song: Song
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var artist: String
    @State private var note: String

    /// Starts from the song's own details, or from suggested ones.
    init(song: Song, title: String? = nil, artist: String? = nil) {
        self.song = song
        let artist = artist ?? song.artist
        _title = State(initialValue: title ?? song.title)
        _artist = State(initialValue: artist == Song.unknownArtist ? "" : artist)
        _note = State(initialValue: song.note)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: "Edit details")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Entry(label: "Title", text: $title)
                    Entry(label: "Artist", text: $artist)
                        .overlay(alignment: .topTrailing) {
                            Button("Swap with title") { Buzz.tick.play(); withAnimation(.smooth(duration: 0.2)) { (title, artist) = (artist, title) } }
                                .font(.inter(13, .semibold)).frame(minHeight: 44).buttonStyle(Press()).padding(.top, -14)
                                .disabled(title.isEmpty || artist.isEmpty).opacity(title.isEmpty || artist.isEmpty ? 0.4 : 1)
                        }
                    Entry(label: "Scratched note", text: $note)
                    Text("Records often carry a message scratched near the label. This one shows under the song while it plays.")
                        .font(.inter(13)).lineSpacing(3).foregroundStyle(Color.grey)
                    WideButton(title: "Save", dark: true, buzz: .done) {
                        library.update(song.id) {
                            let t = title.trimmingCharacters(in: .whitespaces), a = artist.trimmingCharacters(in: .whitespaces)
                            if !t.isEmpty { $0.title = t }
                            $0.artist = a.isEmpty ? Song.unknownArtist : a
                            $0.note = note.trimmingCharacters(in: .whitespaces)
                        }
                        dismiss()
                    }
                    Text("File: \(song.originalName)").font(.inter(13)).foregroundStyle(Color.grey)
                }
                .padding(.horizontal, 22).padding(.top, 8)
            }
        }
        .presentationDetents([.large])
    }
}

private struct NamePlaylist: View {
    let title: String, action: String
    @State var name: String
    let done: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: title)
            VStack(spacing: 18) {
                Entry(label: "Name", text: $name).focused($typing).submitLabel(.done).onSubmit(finish)
                WideButton(title: action, dark: true, action: finish).disabled(clean.isEmpty).opacity(clean.isEmpty ? 0.4 : 1)
            }
            .padding(.horizontal, 22).padding(.top, 8)
            Spacer(minLength: 0)
        }
        .presentationDetents([.height(250)])
        .onAppear { typing = true }
    }

    private func finish() {
        guard !clean.isEmpty else { return }
        dismiss()
        done(clean)
    }
}

/// Choose what goes in, and see at once how many songs that is.
private struct SmartPlaylist: View {
    let playlist: Playlist?
    @Environment(Library.self) private var library
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var rule: Rule
    @State private var name: String

    init(playlist: Playlist?) {
        self.playlist = playlist
        let rule = playlist?.rule ?? Rule()
        _rule = State(initialValue: rule)
        // A name that came from the rule keeps following it.
        _name = State(initialValue: playlist.map { $0.name == rule.name ? "" : $0.name } ?? "")
    }

    private let kinds: [(Rule.Kind, String, String)] = [
        (.added, "Recently added", "New songs come in, older ones leave"),
        (.most, "Most played", "Your favourites, by how often you listen"),
        (.resting, "Not played lately", "Songs you have not heard for a while"),
        (.never, "Never played", "A song leaves once you hear 30 seconds of it"),
        (.words, "By artist or word", "Every song with it in the artist, title or note"),
    ]
    private var ready: Bool { !rule.name.isEmpty }

    var body: some View {
        let songs = library.songs(for: rule)
        VStack(spacing: 0) {
            SheetHead(title: playlist == nil ? "Playlist that fills itself" : "Edit playlist")
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 0) {
                        ForEach(kinds, id: \.0) { kind, title, detail in
                            let on = rule.kind == kind
                            Button { Buzz.tick.play(); withAnimation(.smooth(duration: 0.25)) { rule.kind = kind } } label: {
                                HStack(spacing: 14) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(title).font(.inter(15.5, .semibold))
                                        Text(detail).font(.inter(13)).foregroundStyle(Color.grey)
                                    }
                                    Spacer(minLength: 0)
                                    Tick(on: on)
                                }
                                .frame(minHeight: 58)
                            }
                            .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    if rule.kind == .words { 
                        Entry(label: "Artist or word", text: $rule.words).autocorrectionDisabled().textInputAutocapitalization(.words).submitLabel(.done)
                            // The keyboard covers the line at the bottom, so the count is here too.
                            .overlay(alignment: .topTrailing) {
                                if ready { Text(Clock.count(songs.count)).font(.inter(13, .medium)).foregroundStyle(Color.grey).contentTransition(.numericText()).accessibilityHidden(true) }
                            }
                    }
                    if rule.kind == .added || rule.kind == .resting {
                        chips("How far back", Rule.spans, on: rule.days, name: { $0 == 7 ? "Week" : $0 == 30 ? "Month" : "3 months" }) { rule.days = $0 }
                    }
                    chips("At most", [25, 50, 100, nil], on: rule.limit, name: { $0.map { "\($0)" } ?? "All" }) { rule.limit = $0 }
                    Entry(label: "Name", text: $name, hint: rule.name)
                    Text(songs.isEmpty ? "No songs fit right now. It fills up by itself when some do."
                         : "Right now: \(Clock.count(songs.count)), \(Clock.long(songs.reduce(0) { $0 + $1.duration }))")
                        .font(.inter(14)).foregroundStyle(Color.grey).contentTransition(.numericText())
                    WideButton(title: playlist == nil ? "Make playlist" : "Save", dark: true, buzz: .done, action: save)
                        .disabled(!ready).opacity(ready ? 1 : 0.4)
                }
                .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        }
        .presentationDetents([.large])
    }

    private func chips<T: Hashable>(_ label: String, _ all: [T], on now: T, name: @escaping (T) -> String, pick: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.inter(13, .medium)).foregroundStyle(Color.grey)
            HStack(spacing: 8) {
                ForEach(all, id: \.self) { v in
                    let on = v == now
                    Button { Buzz.tick.play(); withAnimation(.smooth(duration: 0.2)) { pick(v) } } label: {
                        Text(name(v)).font(.inter(14, .semibold)).foregroundStyle(on ? .white : Color.ink)
                            .frame(maxWidth: .infinity, minHeight: 44).plate(Squircle(19), on ? .ink : .light)
                    }
                    .buttonStyle(Press()).accessibilityLabel("\(label): \(name(v))").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func save() {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines), called = typed.isEmpty ? rule.name : typed
        dismiss()
        if let playlist { library.change(playlist.id) { $0.name = called; $0.rule = rule } }
        else { shell.open(.playlist(library.newPlaylist(called, rule: rule).id)) }
    }
}

private struct SongPicker: View {
    let title: String
    var close: String?
    let chosen: Set<UUID>
    let pick: (Song) -> Void
    @Environment(Library.self) private var library
    @Environment(Previewer.self) private var previewer
    @State private var text = ""

    var body: some View {
        let list = text.isEmpty ? library.byTitle : library.search(text)
        VStack(spacing: 0) {
            SheetHead(title: title, close: close)
            SearchField(hint: "Song or artist", text: $text).padding(.horizontal, 22).padding(.vertical, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if list.isEmpty { Quiet(library.songs.isEmpty ? "No songs on this iPhone yet." : "No match.") }
                    ForEach(list) { s in PickRow(song: s, on: chosen.contains(s.id)) { pick(s) } }
                }
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        }
        .onDisappear { previewer.close() }
    }
}

/// Tap the song to hear a part of it, the plus to take it.
private struct PickRow: View {
    let song: Song
    let on: Bool
    let pick: () -> Void
    @Environment(Previewer.self) private var previewer

    var body: some View {
        let hearing = previewer.song == song.id
        HStack(spacing: 4) {
            Button { Buzz.firm.play(); previewer.tap(song) } label: {
                HStack(spacing: 16) {
                    SpinningCover(song: song, size: 48, radius: 21, lift: .thumb, turning: hearing)
                        .overlay { if hearing { PreviewRing(lasts: previewer.lasts).transition(.opacity) } }
                    SongWords(song: song, detail: previewer.failed == song.id ? "This file would not play" : nil)
                }
                .contentShape(.rect)
            }
            .buttonStyle(Press())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(song.title), \(song.artist)")
            .accessibilityHint(hearing ? "Stops the preview" : "Plays a 20 second preview")
            .accessibilityAddTraits(.isButton)
            Button {
                (on ? Buzz.tick : .firm).play()
                // You have decided, so there is no need to hear more.
                if !on, hearing { previewer.stop() }
                pick()
            } label: { Swap(on: "check", off: "plus", isOn: on, size: 23).frame(width: 48, height: 48).contentShape(.rect) }
                .buttonStyle(Press())
                .accessibilityLabel(on ? "Remove \(song.title)" : "Add \(song.title)")
        }
        .padding(.leading, 22).padding(.trailing, 12).frame(minHeight: 70)
        .animation(.smooth(duration: 0.3), value: hearing)
    }
}

/// Fills around the disc while its preview plays.
struct PreviewRing: View {
    let lasts: Double
    @State private var full = false
    var body: some View {
        ZStack {
            Squircle(24.5).stroke(Color.track, lineWidth: 2.5)
            Squircle(24.5).trim(from: 0, to: full ? 1 : 0).stroke(Color.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .padding(-5)
        .onAppear { withAnimation(.linear(duration: lasts)) { full = true } }
        .accessibilityHidden(true)
    }
}

private struct Help: View {
    private let lines = [
        ("The page does not open", "Check that your Mac and iPhone are on the same Wi-Fi. Guest networks in hotels and schools often block this. Your iPhone's own hotspot works too."),
        ("iPhone asked about the local network", "Choose Allow. If you said no, turn it on in Settings, Apps, Deadwax, Local Network."),
        ("It stopped halfway", "Keep Deadwax open and on screen while songs arrive. On the Mac, press the button to send the ones that stopped."),
        ("What it takes", "MP3, M4A, AAC, WAV, AIFF and FLAC. Songs already here are skipped."),
    ]
    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: "Help")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(lines, id: \.0) { l in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l.0).font(.inter(16, .semibold))
                            Text(l.1).font(.inter(15)).lineSpacing(4).foregroundStyle(Color.grey)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 8)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
