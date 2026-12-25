import SwiftUI

/// Keeps the list of suggestions fresh, away from the main thread.
@Observable
final class Cleaner {
    private(set) var findings: [Cleanup.Finding] = []

    func look(at library: Library) async {
        let fresh = await Self.work(library.songs, library.skipped)
        guard !Task.isCancelled, fresh != findings else { return }
        withAnimation(.smooth(duration: 0.3)) { findings = fresh }
    }

    @concurrent nonisolated private static func work(_ songs: [Song], _ skipped: Set<String>) async -> [Cleanup.Finding] {
        Cleanup.look(at: songs, skipped: skipped)
    }
}

/// Suggested fixes for messy details, each one yours to accept, change or skip.
struct CleanScreen: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Previewer.self) private var previewer
    @Environment(Shell.self) private var shell
    @Environment(Cleaner.self) private var cleaner
    @Environment(\.dismiss) private var dismiss
    @State private var undo: (() -> Void)?
    /// The spelling picked for an artist, by finding.
    @State private var picked: [String: String] = [:]
    /// The copy about to go, and the one that stays.
    @State private var leaving: (gone: Song, kept: Song)?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                IconButton("left", "Back") { dismiss() }
                Spacer()
                if let undo {
                    Button("Undo") { Buzz.tap.play(); undo(); withAnimation(.smooth(duration: 0.2)) { self.undo = nil } }
                        .font(.inter(15, .semibold)).padding(.horizontal, 10).frame(minHeight: 44).buttonStyle(Press()).transition(.opacity)
                }
            }
            .overlay { Text("Clean up").font(.inter(17, .semibold)).tracking(-0.17).accessibilityAddTraits(.isHeader) }
            .padding(.horizontal, 12).frame(height: 52)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if cleaner.findings.isEmpty {
                        Quiet("Everything looks tidy. Songs you send later are checked too.")
                    } else {
                        Text("Nothing changes until you say so, and your audio files are never touched. Tap a disc to hear the song.")
                            .font(.inter(14)).lineSpacing(3).foregroundStyle(Color.grey).padding(.top, 6)
                        ForEach(Cleanup.Kind.allCases, id: \.self) { kind in
                            let all = cleaner.findings.filter { $0.kind == kind }
                            if !all.isEmpty {
                                head(kind, all)
                                ForEach(all) { card($0).transition(.opacity.combined(with: .scale(0.97))) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 22).padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
        .background(.white)
        .onDisappear { previewer.close() }
        .confirmationDialog("Delete the \(leaving.map { Clock.short($0.gone.duration) } ?? "") copy?", isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } },
                            titleVisibility: .visible) {
            Button("Delete from iPhone", role: .destructive) { if let leaving { remove(leaving.gone, keeping: leaving.kept) } }
        } message: { Text("This cannot be undone. The other copy takes its place in your playlists. The file on your Mac stays where it is.") }
    }

    // MARK: Pieces

    private func head(_ kind: Cleanup.Kind, _ all: [Cleanup.Finding]) -> some View {
        let (name, note) = words(kind)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(name)
                Text("\(all.count)").font(.inter(15, .medium)).foregroundStyle(Color.grey).contentTransition(.numericText())
                Spacer()
                // Only for the kinds that are safe to take together.
                if all.count > 1, kind == .spelling || kind == .title {
                    Button("Fix all") { fix(all.flatMap(fixes)) }.font(.inter(14, .semibold)).frame(minHeight: 44).buttonStyle(Press())
                }
            }
            .frame(minHeight: 44)
            Text(note).font(.inter(14)).lineSpacing(3).foregroundStyle(Color.grey)
        }
        .padding(.top, 14)
    }

    private func words(_ kind: Cleanup.Kind) -> (String, String) {
        switch kind {
        case .missing: ("Missing artist", "Some names could be read from the file name. The rest are for you to fill in.")
        case .swapped: ("Title and artist swapped", "These look like they are the wrong way round.")
        case .spelling: ("One artist, one name", "Written differently, or with a guest in the artist's name. Guests move next to the title.")
        case .title: ("Messy titles", "Leftovers that are not part of the song's name.")
        case .double: ("Maybe the same song twice", "Different lengths are often different versions, so listen first.")
        }
    }

    private func fixes(_ f: Cleanup.Finding) -> [Cleanup.Fix] { f.written(picked[f.id] ?? f.names.first ?? "") }

    private func card(_ f: Cleanup.Finding) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if f.kind == .double { copies(f) } else {
                if f.names.count > 1 { spellings(f) }
                ForEach(fixes(f), id: \.song) { x in
                    if let s = library.song(x.song), !f.ready || x.title != s.title || x.artist != s.artist { change(s, x) }
                }
            }
            HStack(spacing: 8) {
                switch f.kind {
                case .double: small("Keep both") { skip(f) }
                default:
                    if f.ready { small("Fix", dark: true, buzz: nil) { fix(fixes(f)) } }
                    if let x = f.fixes.first, f.fixes.count == 1 {
                        small(f.ready ? "Edit" : "Add artist", dark: !f.ready) { shell.sheet = .tidy(x) }
                    }
                    small("Skip") { skip(f) }
                }
            }
        }
        .padding(16)
        .plate(Squircle(34), .white, .card)
    }

    private func change(_ s: Song, _ x: Cleanup.Fix) -> some View {
        let same = x.title == s.title && x.artist == s.artist
        return HStack(alignment: .top, spacing: 14) {
            disc(s)
            VStack(alignment: .leading, spacing: 3) {
                Text(x.title).font(.inter(15.5, .semibold))
                Text(x.artist).font(.inter(14)).foregroundStyle(x.artist == Song.unknownArtist ? Color.grey : .ink)
                if !same {
                    Text("Was: \(s.title), \(s.artist)").font(.inter(13)).foregroundStyle(Color.grey).padding(.top, 3)
                }
            }
            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func disc(_ s: Song) -> some View {
        let hearing = previewer.song == s.id
        return Button { Buzz.firm.play(); previewer.tap(s) } label: {
            SpinningCover(song: s, size: 48, radius: 21, lift: .thumb, turning: hearing)
                .overlay { if hearing { PreviewRing(lasts: previewer.lasts).transition(.opacity) } }
        }
        .buttonStyle(Press()).animation(.smooth(duration: 0.3), value: hearing)
        .accessibilityLabel(hearing ? "Stop \(s.title)" : "Hear \(s.title)")
    }

    private func spellings(_ f: Cleanup.Finding) -> some View {
        let now = picked[f.id] ?? f.names[0]
        return VStack(spacing: 8) {
            ForEach(f.names, id: \.self) { n in
                Button { Buzz.tick.play(); withAnimation(.smooth(duration: 0.25)) { picked[f.id] = n } } label: {
                    HStack { Text(n).font(.inter(15, .semibold)); Spacer(); Tick(on: n == now) }.frame(minHeight: 44)
                }
                .buttonStyle(Press()).accessibilityAddTraits(n == now ? .isSelected : [])
            }
        }
    }

    private func copies(_ f: Cleanup.Finding) -> some View {
        let songs = library.songs(f.fixes.map(\.song))
        return ForEach(songs) { s in
            HStack(spacing: 14) {
                disc(s)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.title).font(.inter(15.5, .semibold)).lineLimit(2)
                    Text("\(Clock.short(s.duration))  \u{2022}  \(s.artist)").font(.inter(14)).foregroundStyle(Color.grey).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                Button("Delete") { if let kept = songs.first(where: { $0.id != s.id }) { Buzz.warn.play(); leaving = (s, kept) } }
                    .font(.inter(14, .semibold)).fixedSize().frame(minHeight: 44).buttonStyle(Press())
                    .accessibilityLabel("Delete the \(Clock.short(s.duration)) copy")
            }
        }
    }

    private func small(_ name: String, dark: Bool = false, buzz: Buzz? = .tap, _ act: @escaping () -> Void) -> some View {
        Button { buzz?.play(); act() } label: {
            Text(name).font(.inter(14, .semibold)).foregroundStyle(dark ? .white : Color.ink)
                .frame(maxWidth: .infinity, minHeight: 44).plate(Squircle(19), dark ? .ink : .light)
        }
        .buttonStyle(Press())
    }

    // MARK: What the buttons do

    private func fix(_ all: [Cleanup.Fix]) {
        let old = library.apply(all)
        guard !old.isEmpty else { return }
        shell.say("\(Clock.count(old.count)) fixed")
        withAnimation(.smooth(duration: 0.2)) { undo = { library.apply(old) } }
    }

    private func skip(_ f: Cleanup.Finding) {
        library.skip(f.id)
        withAnimation(.smooth(duration: 0.2)) { undo = { library.skip(f.id, false) } }
    }

    private func remove(_ gone: Song, keeping kept: Song) {
        Buzz.firm.play()
        previewer.close()
        library.hand(over: gone.id, to: kept.id)
        player.delete(gone)
        // What was undone before may have been about this song.
        undo = nil
    }
}
