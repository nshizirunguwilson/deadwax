import AVFoundation

/// Where everything lives on the phone.
nonisolated enum Shelf {
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Deadwax", isDirectory: true)
        for folder in ["Music", "Covers"] {
            try? FileManager.default.createDirectory(at: base.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        return base
    }()

    static func music(_ file: String) -> URL { root.appendingPathComponent("Music").appendingPathComponent(file) }
    static func cover(_ id: UUID, small: Bool) -> URL {
        root.appendingPathComponent("Covers").appendingPathComponent(id.uuidString + (small ? "-s.jpg" : "-l.jpg"))
    }
    static let index = root.appendingPathComponent("library.json")
    static let session = root.appendingPathComponent("session.json")

    static let kinds: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "aifc", "flac", "caf"]
}

/// Reads a finished upload and makes a song of it. Runs off the main thread.
nonisolated enum Importer {
    @concurrent
    static func take(_ upload: URL, named name: String, knownArtists: Set<String>) async throws -> Song {
        let id = UUID()
        let ext = (name as NSString).pathExtension.lowercased()
        let home = Shelf.music(id.uuidString + "." + ext)
        try FileManager.default.moveItem(at: upload, to: home)
        do {
            let asset = AVURLAsset(url: home, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let (seconds, tags) = try await asset.load(.duration, .commonMetadata)
            let loudness = try Loudness.measure(home)
            let edges = Silence.edges(home, loudness: loudness)

            var title: String?, artist: String?
            for tag in tags {
                switch tag.commonKey {
                case .commonKeyTitle: if title == nil { title = try? await tag.load(.stringValue) }
                case .commonKeyArtist: if artist == nil { artist = try? await tag.load(.stringValue) }
                default: break
                }
            }
            let words = TitleTidy.tidy(fileName: name, tagTitle: title, tagArtist: artist, knownArtists: knownArtists)
            try Discs.make(id, loudness: loudness)

            let bytes = (try? FileManager.default.attributesOfItem(atPath: home.path)[.size] as? Int) ?? 0
            return Song(id: id, file: home.lastPathComponent, originalName: name, bytes: bytes,
                        title: words.title, artist: words.artist ?? Song.unknownArtist,
                        duration: seconds.seconds, loudness: loudness, head: edges?.head, tail: edges?.tail)
        } catch {
            for url in [home, Shelf.cover(id, small: true), Shelf.cover(id, small: false)] {
                try? FileManager.default.removeItem(at: url)
            }
            throw error
        }
    }
}
