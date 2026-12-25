import CoreGraphics
import Foundation

/// Draws a cover from the song itself: one ring per stretch of time, first
/// second at the centre, louder stretches drawn darker. The outline bends with
/// the loudness too, so no two songs share a shape.
nonisolated enum RingCover {
    /// Where the hole is, from 0 to 1 across and down the picture. A disc turns around this point.
    static func hole(_ loudness: Data) -> (x: Double, y: Double) {
        var dice = Dice(loudness)
        let (x, y) = dice.middle()
        return ((1 + x) / 2, (1 + y) / 2)
    }

    /// Chance that always falls the same way for the same song.
    private struct Dice {
        var seed: UInt64 = 1469598103934665603
        init(_ loudness: Data) { for b in loudness { seed = (seed ^ UInt64(b)) &* 1099511628211 } }
        mutating func roll(_ lo: Double, _ hi: Double) -> Double {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return lo + (hi - lo) * Double(seed % 100_000) / 100_000
        }
        /// Must be the first thing rolled.
        mutating func middle() -> (Double, Double) { (roll(-0.07, 0.07), roll(-0.07, 0.07)) }
    }

    static func draw(loudness: Data, size: Int, rings: Int, grain: Bool) -> CGImage? {
        guard loudness.count > 24 else { return nil }
        let e = loudness.map { Double($0) / 255 }
        let narrow = smooth(e, 2), wide = smooth(e, 6)

        var dice = Dice(loudness)
        func random(_ lo: Double, _ hi: Double) -> Double { dice.roll(lo, hi) }
        let (cx, cy) = dice.middle()
        var stretch = (0..<12).map { i in
            let a = i * e.count / 12, b = (i + 1) * e.count / 12
            return e[a..<b].reduce(0, +) / Double(b - a)
        }
        let mean = stretch.reduce(0, +) / 12
        let spread = (stretch.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / 12).squareRoot() + 1e-6
        stretch = stretch.map { ($0 - mean) / spread }

        // Both the outline and the wobble depend mostly on angle, so work them out once.
        let turns = 2048
        let outline = (0..<turns).map { i -> Double in
            let a = Double(i) / Double(turns) * 2 * .pi
            return (1...6).reduce(0.70) { r, h in
                r + 0.026 / pow(Double(h), 0.7) * stretch[h] * cos(Double(h) * a + stretch[h + 5] * 2)
            }
        }
        let harmonics = [2.0, 3, 5, 8, 13].map { (h: $0, phase: random(0, 6), pull: random(4, 9)) }

        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        let ink = (23.0, 27.0, 38.0), n = Double(rings), last = Double(e.count - 1), s = Double(size)
        for py in 0..<size {
            for px in 0..<size {
                let x = Double(px) / s * 2 - 1 - cx, y = Double(py) / s * 2 - 1 - cy
                let r = (x * x + y * y).squareRoot()
                let k = (py * size + px) * 4
                let noise = grain ? random(-1, 1) : 0
                guard r < 0.95 else {
                    write(&pixels, k, ink.0 + noise * 2, ink.1 + noise * 2, ink.2 + noise * 2); continue
                }
                let a = atan2(y, x), turn = (a < 0 ? a + 2 * .pi : a) / (2 * .pi)
                let t = r / outline[min(turns - 1, Int(turn * Double(turns)))]
                var wobble = 0.0
                for m in harmonics { wobble += 0.010 * sin(m.h * a + m.phase) * sin(t * m.pull) }
                let at = min(1, max(0, t + wobble * min(1, t * 2)))
                let here = narrow[Int(at * last)]
                let ring = floor(min(at, 0.9999) * n), phase = min(at, 0.9999) * n - ring
                let width = 0.10 + 0.55 * wide[Int((ring + 0.5) / n * last)]
                let line = 1 / (1 + exp((abs(phase - 0.5) * 2 - width) * 14))
                let paper = 226 - 125 * line - 14 * here + noise * (grain ? 7 : 0)
                let mask = min(1, max(0, (1 - t) * s * 0.35)) * min(1, max(0, (r - (grain ? 0.018 : 0.03)) * s * 0.5))
                write(&pixels, k,
                      paper * mask + (ink.0 + noise * 2) * (1 - mask),
                      (paper * 1.01 + 1) * mask + (ink.1 + noise * 2) * (1 - mask),
                      (paper * 1.05 + 6) * mask + (ink.2 + noise * 2) * (1 - mask))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func write(_ p: inout [UInt8], _ k: Int, _ r: Double, _ g: Double, _ b: Double) {
        p[k] = UInt8(min(255, max(0, r))); p[k + 1] = UInt8(min(255, max(0, g))); p[k + 2] = UInt8(min(255, max(0, b)))
    }

    private static func smooth(_ v: [Double], _ reach: Int) -> [Double] {
        v.indices.map { i in
            let r = max(0, i - reach)...min(v.count - 1, i + reach)
            return v[r].reduce(0, +) / Double(r.count)
        }
    }
}
