import Foundation
import CoreGraphics

enum ColorExtractor {
    struct Suggestion: Identifiable {
        var id: String
        var name: String
        var swatches: [ColorSwatch]
    }

    // MARK: Extraction

    static func extract(from url: URL, kind: MediaKind) async -> ColorPalette? {
        let image: CGImage?
        switch kind {
        case .image: image = MediaDecoding.thumbnailImage(at: url, maxPixel: 64)
        case .video: image = await MediaDecoding.videoFrame(at: url, fraction: 0.3, maxPixel: 64)
        }
        guard let cg = image else { return nil }
        return palette(from: cg)
    }

    static func palette(from cgImage: CGImage) -> ColorPalette {
        let maxSide = 64
        let scale = min(1.0, Double(maxSide) / Double(max(cgImage.width, cgImage.height, 1)))
        let w = max(1, Int((Double(cgImage.width) * scale).rounded()))
        let h = max(1, Int((Double(cgImage.height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn: Bool = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        if !drawn { return fallbackPalette() }
        // Un-premultiply so colours are true.
        var i = 0
        while i < pixels.count {
            let a = Int(pixels[i + 3])
            if a > 0 && a < 255 {
                pixels[i] = UInt8(min(255, Int(pixels[i]) * 255 / a))
                pixels[i + 1] = UInt8(min(255, Int(pixels[i + 1]) * 255 / a))
                pixels[i + 2] = UInt8(min(255, Int(pixels[i + 2]) * 255 / a))
            }
            i += 4
        }
        return quantize(rgba: pixels, width: w, height: h, k: 6)
    }

    private static func fallbackPalette() -> ColorPalette {
        let g = ColorSwatch(r: 0.5, g: 0.5, b: 0.5)
        return ColorPalette(dominant: g, secondary: g, accent: g, background: g, swatches: [g])
    }

    // MARK: Pure k-means

    private struct Cluster {
        var r: Double, g: Double, b: Double
        var count = 0
    }

    /// Deterministic k-means over RGBA pixels (alpha < 16 ignored).
    static func quantize(rgba: [UInt8], width: Int, height: Int, k: Int) -> ColorPalette {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return fallbackPalette() }
        var pts: [(Double, Double, Double)] = []
        var isBorder: [Bool] = []
        pts.reserveCapacity(width * height)
        let bx = max(1, Int((Double(width) * 0.1).rounded(.up)))
        let by = max(1, Int((Double(height) * 0.1).rounded(.up)))
        for y in 0..<height {
            for x in 0..<width {
                let o = (y * width + x) * 4
                if rgba[o + 3] < 16 { continue }
                pts.append((Double(rgba[o]) / 255, Double(rgba[o + 1]) / 255, Double(rgba[o + 2]) / 255))
                isBorder.append(x < bx || x >= width - bx || y < by || y >= height - by)
            }
        }
        guard !pts.isEmpty else { return fallbackPalette() }
        let kk = max(1, min(k, pts.count))

        // Deterministic seeding: farthest-point from the mean, then farthest from chosen centres.
        var mean = (0.0, 0.0, 0.0)
        for p in pts { mean.0 += p.0; mean.1 += p.1; mean.2 += p.2 }
        let n = Double(pts.count)
        mean = (mean.0 / n, mean.1 / n, mean.2 / n)
        func dist(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
            let dr = a.0 - b.0, dg = a.1 - b.1, db = a.2 - b.2
            return dr * dr + dg * dg + db * db
        }
        var centres: [(Double, Double, Double)] = []
        var firstIdx = 0, firstBest = -1.0
        for (i, p) in pts.enumerated() {
            let d = dist(p, mean)
            if d > firstBest { firstBest = d; firstIdx = i }
        }
        centres.append(pts[firstIdx])
        var minD = pts.map { dist($0, centres[0]) }
        while centres.count < kk {
            var idx = 0, best = -1.0
            for i in 0..<pts.count where minD[i] > best { best = minD[i]; idx = i }
            if best <= 0 { break }
            let c = pts[idx]
            centres.append(c)
            for i in 0..<pts.count { minD[i] = min(minD[i], dist(pts[i], c)) }
        }

        var assign = [Int](repeating: 0, count: pts.count)
        var clusters = [Cluster](repeating: Cluster(r: 0, g: 0, b: 0), count: centres.count)
        for _ in 0..<12 {
            var sums = [Cluster](repeating: Cluster(r: 0, g: 0, b: 0), count: centres.count)
            for (i, p) in pts.enumerated() {
                var bi = 0, bd = Double.greatestFiniteMagnitude
                for (ci, c) in centres.enumerated() {
                    let d = dist(p, c)
                    if d < bd { bd = d; bi = ci }
                }
                assign[i] = bi
                sums[bi].r += p.0; sums[bi].g += p.1; sums[bi].b += p.2; sums[bi].count += 1
            }
            for ci in 0..<centres.count where sums[ci].count > 0 {
                let c = Double(sums[ci].count)
                centres[ci] = (sums[ci].r / c, sums[ci].g / c, sums[ci].b / c)
            }
            clusters = sums
        }
        for ci in 0..<clusters.count where clusters[ci].count > 0 {
            clusters[ci].r = centres[ci].0; clusters[ci].g = centres[ci].1; clusters[ci].b = centres[ci].2
        }

        let order = clusters.indices.filter { clusters[$0].count > 0 }.sorted {
            clusters[$0].count != clusters[$1].count ? clusters[$0].count > clusters[$1].count : $0 < $1
        }
        func swatch(_ i: Int) -> ColorSwatch { ColorSwatch(r: clusters[i].r, g: clusters[i].g, b: clusters[i].b) }
        let swatches = order.map { swatch($0) }
        guard let first = order.first else { return fallbackPalette() }
        let dominant = swatch(first)

        func distinct(_ a: ColorSwatch, _ b: ColorSwatch) -> Bool {
            dist((a.r, a.g, a.b), (b.r, b.g, b.b)) > 0.02
        }
        let secondary = order.dropFirst().map { swatch($0) }.first { distinct($0, dominant) } ?? dominant

        // Accent: most saturated cluster with meaningful population, distinct from dominant.
        let minCount = max(1, pts.count / 50)
        var accent: ColorSwatch?
        var bestScore = -1.0
        for i in order where clusters[i].count >= minCount {
            let s = swatch(i)
            let hsb = s.hsb
            guard distinct(s, dominant) else { continue }
            let score = hsb.s * (0.4 + 0.6 * hsb.v)
            if score > bestScore { bestScore = score; accent = s }
        }
        let accentFinal = accent ?? secondary

        // Background: dominant cluster among the outer ring.
        var ringCounts = [Int](repeating: 0, count: clusters.count)
        for i in 0..<pts.count where isBorder[i] { ringCounts[assign[i]] += 1 }
        var background = dominant
        var bestRing = 0
        for i in order where ringCounts[i] > bestRing { bestRing = ringCounts[i]; background = swatch(i) }

        return ColorPalette(dominant: dominant, secondary: secondary, accent: accentFinal,
                            background: background, swatches: swatches, manualAccent: nil)
    }

    // MARK: Suggestions

    static func suggestions(for palette: ColorPalette) -> [Suggestion] {
        let base = palette.effectiveAccent
        let hsb = base.hsb
        let h = hsb.h
        let s = max(hsb.s, 0.35)
        func mk(_ hue: Double, _ sat: Double, _ val: Double) -> ColorSwatch {
            ColorSwatch.fromHSB(h: hue, s: min(max(sat, 0), 1), v: min(max(val, 0), 1))
        }
        let vibrant = [0.0, 0.04, -0.04, 0.08, -0.08].map { mk(h + $0, 0.85, 0.95) }
        let soft = [0.0, 0.03, -0.03, 0.06, -0.06].map { mk(h + $0, 0.28, 0.96) }
        let dark = [0.0, 0.03, -0.03, 0.06, -0.06].enumerated().map { mk(h + $1, s * 0.8, 0.18 + Double($0) * 0.06) }
        let light = [0.0, 0.03, -0.03, 0.06, -0.06].enumerated().map { mk(h + $1, 0.12 + Double($0) * 0.02, 0.97 - Double($0) * 0.02) }
        let comp = [0.5, 0.5, 0.42, 0.58, 0.0].enumerated().map { i, off in
            i == 4 ? mk(h, s, 0.9) : mk(h + off, s, i == 1 ? 0.6 : 0.9)
        }
        return [
            Suggestion(id: "vibrant", name: "Vibrant", swatches: vibrant),
            Suggestion(id: "soft", name: "Soft", swatches: soft),
            Suggestion(id: "dark", name: "Dark", swatches: dark),
            Suggestion(id: "light", name: "Light", swatches: light),
            Suggestion(id: "complementary", name: "Complementary", swatches: comp)
        ]
    }
}
