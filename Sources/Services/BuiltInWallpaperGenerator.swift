import Foundation
import CoreGraphics

/// Original procedural wallpapers drawn with Core Graphics. No third-party or trademarked artwork.
enum BuiltInWallpaperGenerator {
    enum Style { case linear, glow, waves, duotone, hills }

    struct Spec: Sendable {
        var name: String
        var category: String
        var style: Style
        var colors: [String]   // hex, first = background / start
        var angle: Double      // degrees, for gradients
        var seed: UInt64
    }

    static let specs: [Spec] = [
        Spec(name: "Aurora Dusk", category: "Gradient", style: .linear, colors: ["#1B1464", "#6A3DE8", "#FF6FB5"], angle: 35, seed: 1),
        Spec(name: "Citrus Haze", category: "Gradient", style: .linear, colors: ["#FF9A3C", "#FFD36B", "#FFF1C2"], angle: 120, seed: 2),
        Spec(name: "Lagoon Glass", category: "Gradient", style: .glow, colors: ["#04293A", "#0FA3B1", "#B5F2EA"], angle: 200, seed: 3),
        Spec(name: "Rose Quartz", category: "Gradient", style: .glow, colors: ["#3A1C4A", "#E0529C", "#FFC2D4"], angle: 300, seed: 4),
        Spec(name: "Tidal Layers", category: "Abstract", style: .waves, colors: ["#0B132B", "#1C6E8C", "#5BC0BE", "#E0FBFC"], angle: 0, seed: 5),
        Spec(name: "Ember Drift", category: "Abstract", style: .waves, colors: ["#1A0A14", "#7A1F3D", "#E8572A", "#FFC857"], angle: 0, seed: 6),
        Spec(name: "Violet Silk", category: "Abstract", style: .waves, colors: ["#120B2E", "#4B2A9B", "#9D6BFF", "#F0DFFF"], angle: 0, seed: 7),
        Spec(name: "Meadow Flow", category: "Abstract", style: .waves, colors: ["#0E2A1F", "#2C7A4B", "#8FD18A", "#F4FBD9"], angle: 0, seed: 8),
        Spec(name: "Slate Moon", category: "Minimal", style: .duotone, colors: ["#1E2430", "#D9DEE8"], angle: 0, seed: 9),
        Spec(name: "Paper Sun", category: "Minimal", style: .duotone, colors: ["#F3EBDD", "#E4572E"], angle: 0, seed: 10),
        Spec(name: "Mint Horizon", category: "Minimal", style: .duotone, colors: ["#DDF3EA", "#1F6F5C"], angle: 0, seed: 11),
        Spec(name: "Coastal Ridge", category: "macOS Inspired", style: .hills, colors: ["#FF9E7A", "#FFD7A8", "#3B2F6B", "#1F2A5C", "#0E1736"], angle: 0, seed: 12),
        Spec(name: "Canyon Glow", category: "macOS Inspired", style: .hills, colors: ["#FFB347", "#FFE2A9", "#B5472F", "#7A2E3A", "#3A1A38"], angle: 0, seed: 13),
        Spec(name: "Midnight Bloom", category: "macOS Inspired", style: .hills, colors: ["#6C4CE0", "#C9A7FF", "#2A1F6B", "#161248", "#0A0826"], angle: 0, seed: 14)
    ]

    static let canvas = CGSize(width: 3840, height: 2160)

    @MainActor
    static func generateIfNeeded(library: LibraryStore, importer: ImportManager) async {
        guard !library.builtInsGenerated else { return }
        let paths = library.paths
        try? FileManager.default.createDirectory(at: paths.media, withIntermediateDirectories: true)
        var succeeded = 0
        for spec in specs {
            if library.items.contains(where: { $0.isBuiltIn && $0.name == spec.name }) { succeeded += 1; continue }
            let target = paths.media.appendingPathComponent("\(UUID().uuidString).jpg")
            let ok: Bool = await Task.detached(priority: .utility) { writeWallpaper(spec, to: target) }.value
            guard ok else { continue }
            do {
                _ = try await importer.registerGeneratedFile(at: target, name: spec.name, derivedFrom: nil, recipe: nil,
                                                             category: spec.category, isBuiltIn: true)
                succeeded += 1
            } catch {
                try? FileManager.default.removeItem(at: target)
            }
        }
        if succeeded > 0 { library.markBuiltInsGenerated() }
    }

    // MARK: Rendering

    static func writeWallpaper(_ spec: Spec, to url: URL) -> Bool {
        guard let image = render(spec) else { return false }
        return MediaDecoding.writeJPEG(image, to: url, quality: 0.9)
    }

    private struct SeededRandom {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 33) & 0xFFFFFF) / Double(0x1000000)
        }
    }

    private static func color(_ hex: String, alpha: CGFloat = 1) -> CGColor {
        let s = ColorSwatch(hex: hex) ?? ColorSwatch(r: 0.5, g: 0.5, b: 0.5)
        return CGColor(srgbRed: CGFloat(s.r), green: CGFloat(s.g), blue: CGFloat(s.b), alpha: alpha)
    }

    private static func gradient(_ hexes: [String]) -> CGGradient? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let cols = hexes.map { color($0) }
        var locs: [CGFloat] = []
        for i in 0..<cols.count { locs.append(cols.count == 1 ? 0 : CGFloat(i) / CGFloat(cols.count - 1)) }
        return CGGradient(colorsSpace: space, colors: cols as CFArray, locations: locs)
    }

    static func render(_ spec: Spec) -> CGImage? {
        let w = Int(canvas.width), h = Int(canvas.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        var rng = SeededRandom(seed: spec.seed)
        let size = canvas
        switch spec.style {
        case .linear: drawLinear(ctx, size: size, spec: spec)
        case .glow: drawGlow(ctx, size: size, spec: spec, rng: &rng)
        case .waves: drawWaves(ctx, size: size, spec: spec, rng: &rng)
        case .duotone: drawDuotone(ctx, size: size, spec: spec, rng: &rng)
        case .hills: drawHills(ctx, size: size, spec: spec, rng: &rng)
        }
        return ctx.makeImage()
    }

    private static func fillLinear(_ ctx: CGContext, size: CGSize, hexes: [String], angle: Double) {
        guard let g = gradient(hexes) else { return }
        let a = angle * Double.pi / 180
        let cx = size.width / 2, cy = size.height / 2
        let r = (size.width * abs(cos(a)) + size.height * abs(sin(a))) / 2
        let dx = CGFloat(cos(a)) * r, dy = CGFloat(sin(a)) * r
        ctx.drawLinearGradient(g, start: CGPoint(x: cx - dx, y: cy - dy), end: CGPoint(x: cx + dx, y: cy + dy),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func radialGlow(_ ctx: CGContext, center: CGPoint, radius: CGFloat, hex: String, alpha: CGFloat) {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let colors = [color(hex, alpha: alpha), color(hex, alpha: 0)]
        guard let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) else { return }
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    private static func drawLinear(_ ctx: CGContext, size: CGSize, spec: Spec) {
        fillLinear(ctx, size: size, hexes: spec.colors, angle: spec.angle)
        radialGlow(ctx, center: CGPoint(x: size.width * 0.78, y: size.height * 0.75), radius: size.width * 0.45,
                   hex: spec.colors.last ?? "#FFFFFF", alpha: 0.35)
    }

    private static func drawGlow(_ ctx: CGContext, size: CGSize, spec: Spec, rng: inout SeededRandom) {
        fillLinear(ctx, size: size, hexes: [spec.colors[0], spec.colors[1]], angle: spec.angle)
        for i in 0..<5 {
            let c = CGPoint(x: size.width * CGFloat(0.1 + 0.8 * rng.next()), y: size.height * CGFloat(0.1 + 0.8 * rng.next()))
            let hex = spec.colors[1 + (i % (spec.colors.count - 1))]
            radialGlow(ctx, center: c, radius: size.width * CGFloat(0.25 + 0.2 * rng.next()), hex: hex, alpha: 0.55)
        }
        radialGlow(ctx, center: CGPoint(x: size.width * 0.3, y: size.height * 0.7), radius: size.width * 0.4,
                   hex: spec.colors[2], alpha: 0.45)
    }

    private static func wavePath(size: CGSize, baseline: CGFloat, amplitude: CGFloat, phase: Double, frequency: Double) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        var x: CGFloat = 0
        let step: CGFloat = 16
        while x <= size.width + step {
            let t = Double(x / size.width) * Double.pi * 2 * frequency + phase
            let y = baseline + amplitude * CGFloat(sin(t) * 0.65 + sin(t * 2.3 + phase) * 0.35)
            path.addLine(to: CGPoint(x: x, y: y))
            x += step
        }
        path.addLine(to: CGPoint(x: size.width + step, y: 0))
        path.closeSubpath()
        return path
    }

    private static func drawWaves(_ ctx: CGContext, size: CGSize, spec: Spec, rng: inout SeededRandom) {
        fillLinear(ctx, size: size, hexes: [spec.colors[0], spec.colors[1]], angle: 90)
        let layers = 7
        for i in 0..<layers {
            let f = CGFloat(i) / CGFloat(layers - 1)
            let baseline = size.height * (0.15 + 0.7 * (1 - f))
            let amp = size.height * CGFloat(0.05 + 0.05 * rng.next())
            let phase = rng.next() * Double.pi * 2
            let hex = spec.colors[1 + Int(f * Double(spec.colors.count - 2) + 0.5)]
            ctx.addPath(wavePath(size: size, baseline: baseline, amplitude: amp, phase: phase, frequency: 0.8 + 0.5 * rng.next()))
            ctx.setFillColor(color(hex, alpha: 0.42))
            ctx.fillPath()
        }
        radialGlow(ctx, center: CGPoint(x: size.width * 0.8, y: size.height * 0.85), radius: size.width * 0.35,
                   hex: spec.colors[spec.colors.count - 1], alpha: 0.4)
    }

    private static func drawDuotone(_ ctx: CGContext, size: CGSize, spec: Spec, rng: inout SeededRandom) {
        ctx.setFillColor(color(spec.colors[0]))
        ctx.fill(CGRect(origin: .zero, size: size))
        let radius = size.height * 0.26
        let center = CGPoint(x: size.width * CGFloat(0.4 + 0.2 * rng.next()), y: size.height * CGFloat(0.5 + 0.1 * rng.next()))
        radialGlow(ctx, center: center, radius: radius * 2.6, hex: spec.colors[1], alpha: 0.18)
        ctx.setFillColor(color(spec.colors[1]))
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        // Quiet horizon band.
        ctx.setFillColor(color(spec.colors[1], alpha: 0.12))
        ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.28))
    }

    private static func drawHills(_ ctx: CGContext, size: CGSize, spec: Spec, rng: inout SeededRandom) {
        // colors: [sky top glow, sky horizon, hill1 (far) ... hillN (near)]
        fillLinear(ctx, size: size, hexes: [spec.colors[spec.colors.count - 1], spec.colors[0], spec.colors[1]], angle: 90)
        radialGlow(ctx, center: CGPoint(x: size.width * 0.62, y: size.height * 0.5), radius: size.width * 0.5,
                   hex: spec.colors[1], alpha: 0.8)
        let hillColors = Array(spec.colors.dropFirst(2))
        for (i, hex) in hillColors.enumerated() {
            let f = CGFloat(i) / CGFloat(max(1, hillColors.count))
            let baseline = size.height * (0.42 - 0.3 * f)
            let amp = size.height * CGFloat(0.07 + 0.05 * rng.next())
            let phase = rng.next() * Double.pi * 2
            ctx.addPath(wavePath(size: size, baseline: baseline, amplitude: amp, phase: phase, frequency: 0.6 + 0.4 * Double(f)))
            ctx.setFillColor(color(hex))
            ctx.fillPath()
        }
    }
}
