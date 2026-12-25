import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Every song's picture is its own ring disc. Artwork inside the audio file is left alone and never shown.
nonisolated enum Discs {
    static func make(_ id: UUID, loudness: Data) throws {
        // Fewer, bolder rings when small, or they shimmer. Drawn double size to smooth the lines.
        guard let small = RingCover.draw(loudness: loudness, size: 440, rings: 15, grain: false).flatMap({ resize($0, to: 220) }),
              let large = RingCover.draw(loudness: loudness, size: 900, rings: 46, grain: true) else { throw CocoaError(.fileReadCorruptFile) }
        try save(large, to: Shelf.cover(id, small: false))
        try save(small, to: Shelf.cover(id, small: true))
    }

    /// Deadwax used to show cover photos. Songs that still have one get their disc, once.
    @concurrent
    static func replacePhotos(_ songs: [Song], done: @MainActor @Sendable (UUID) -> Void) async {
        let mark = Shelf.root.appendingPathComponent("Covers/discs-only")
        guard !FileManager.default.fileExists(atPath: mark.path) else { return }
        var all = true
        for song in songs {
            if Task.isCancelled { return }
            let file = Shelf.cover(song.id, small: true)
            // No file means the song was deleted meanwhile.
            guard FileManager.default.fileExists(atPath: file.path), !isDisc(file) else { continue }
            do { try make(song.id, loudness: song.loudness); await done(song.id) } catch { all = false }
        }
        if all { try? Data().write(to: mark) }
    }

    /// A disc has plain ink in all four corners and halfway along each edge.
    static func isDisc(_ file: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        let n = 21
        var p = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = p.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return false }
        let e = n - 1, m = n / 2
        return [(0, 0), (m, 0), (e, 0), (0, m), (e, m), (0, e), (m, e), (e, e)].allSatisfy { x, y in
            let k = (y * n + x) * 4
            return abs(Int(p[k]) - 23) < 9 && abs(Int(p[k + 1]) - 27) < 9 && abs(Int(p[k + 2]) - 38) < 9
        }
    }

    private static func resize(_ image: CGImage, to size: Int) -> CGImage? {
        guard let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        return c.makeImage()
    }

    private static func save(_ image: CGImage, to url: URL) throws {
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
    }
}
