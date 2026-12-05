import Foundation
import CoreGraphics

enum MediaKind: String, Codable, CaseIterable, Hashable {
    case image
    case video
    var title: String { self == .image ? "Static" : "Live" }
}

/// sRGB colour stored as plain doubles so it is trivially Codable.
struct ColorSwatch: Codable, Hashable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0), 1); self.g = min(max(g, 0), 1); self.b = min(max(b, 0), 1)
    }

    init?(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// Perceived luminance 0...1
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    var hsb: (h: Double, s: Double, v: Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    static func fromHSB(h: Double, s: Double, v: Double) -> ColorSwatch {
        let hh = (h - floor(h)) * 6, c = v * s, x = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double)
        switch Int(hh) {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return ColorSwatch(r: r + m, g: g + m, b: b + m)
    }
}

struct ColorPalette: Codable, Hashable {
    var dominant: ColorSwatch
    var secondary: ColorSwatch
    var accent: ColorSwatch
    var background: ColorSwatch
    /// Whole palette, ordered by pixel population (most common first).
    var swatches: [ColorSwatch]
    /// User override; never overwritten by re-extraction.
    var manualAccent: ColorSwatch?
    var effectiveAccent: ColorSwatch { manualAccent ?? accent }
}

struct EditRecipe: Codable, Hashable {
    /// Normalised crop rect (0...1, origin top-left). nil = no crop.
    var cropRect: CGRect?
    var rotationQuarterTurns: Int = 0
    var flipHorizontal = false
    var flipVertical = false
    var brightness: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var blur: Double = 0
    var aspectPreset: String?
    var trimStart: Double?
    var trimEnd: Double?
    var speed: Double = 1
    var muted = true
}

struct WallpaperItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var kind: MediaKind
    /// File name inside `AppPaths.media` (or edits). Always relative.
    var storedFileName: String
    var originalFileName: String
    var sourcePath: String?
    var fileSize: Int64 = 0
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var duration: Double?
    var codec: String?
    var frameRate: Double?
    var hasAudio: Bool?
    var contentHash: String?
    var perceptualHash: UInt64?
    var category: String?
    var isFavorite = false
    var addedAt = Date()
    var lastUsedAt: Date?
    var useCount = 0
    var palette: ColorPalette?
    var isBuiltIn = false
    var importFolder: String?
    var derivedFrom: UUID?
    var savedEffects: EffectSettings?
    var editRecipe: EditRecipe?
    /// Foreground cut-out PNG (in `AppPaths.layers`) for parallax.
    var parallaxLayerFileName: String?

    init(id: UUID = UUID(), name: String, kind: MediaKind, storedFileName: String, originalFileName: String) {
        self.id = id; self.name = name; self.kind = kind
        self.storedFileName = storedFileName; self.originalFileName = originalFileName
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, storedFileName, originalFileName, sourcePath, fileSize, pixelWidth, pixelHeight
        case duration, codec, frameRate, hasAudio, contentHash, perceptualHash, category, isFavorite, addedAt
        case lastUsedAt, useCount, palette, isBuiltIn, importFolder, derivedFrom, savedEffects, editRecipe
        case parallaxLayerFileName
    }

    // Tolerant decoding so data written by older versions keeps loading.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(MediaKind.self, forKey: .kind)
        storedFileName = try c.decode(String.self, forKey: .storedFileName)
        originalFileName = try c.decodeIfPresent(String.self, forKey: .originalFileName) ?? storedFileName
        sourcePath = try c.decodeIfPresent(String.self, forKey: .sourcePath)
        fileSize = try c.decodeIfPresent(Int64.self, forKey: .fileSize) ?? 0
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth) ?? 0
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        codec = try c.decodeIfPresent(String.self, forKey: .codec)
        frameRate = try c.decodeIfPresent(Double.self, forKey: .frameRate)
        hasAudio = try c.decodeIfPresent(Bool.self, forKey: .hasAudio)
        contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash)
        perceptualHash = try c.decodeIfPresent(UInt64.self, forKey: .perceptualHash)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        useCount = try c.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        palette = try c.decodeIfPresent(ColorPalette.self, forKey: .palette)
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        importFolder = try c.decodeIfPresent(String.self, forKey: .importFolder)
        derivedFrom = try c.decodeIfPresent(UUID.self, forKey: .derivedFrom)
        savedEffects = try c.decodeIfPresent(EffectSettings.self, forKey: .savedEffects)
        editRecipe = try c.decodeIfPresent(EditRecipe.self, forKey: .editRecipe)
        parallaxLayerFileName = try c.decodeIfPresent(String.self, forKey: .parallaxLayerFileName)
    }

    var fileExtension: String { (storedFileName as NSString).pathExtension.lowercased() }
    var formatLabel: String { fileExtension.uppercased() }
    var isLive: Bool { kind == .video }
    var resolutionLabel: String { pixelWidth > 0 ? "\(pixelWidth) × \(pixelHeight)" : "—" }
    var aspectRatio: Double { pixelHeight > 0 ? Double(pixelWidth) / Double(pixelHeight) : 16.0 / 9.0 }

    var durationLabel: String {
        guard let d = duration else { return "—" }
        let s = Int(d.rounded()); return String(format: "%d:%02d", s / 60, s % 60)
    }

    var fileSizeLabel: String { ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file) }
}

struct WallpaperCollection: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var itemIDs: [UUID] = []
    var createdAt = Date()
    var symbol: String = "rectangle.stack"
    /// Set when the collection was created by a folder import.
    var sourceFolder: String?
}

struct AmbientSound: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var category: String
    var storedFileName: String
    var duration: Double?
    var fileSize: Int64 = 0
    var addedAt = Date()

    static let categories = ["Rain", "Ocean", "Forest", "Waterfall", "Wind", "Night", "Fireplace", "Other"]
}

enum WallpaperCategories {
    static let staticCategories = ["Abstract", "macOS Inspired", "Gradient", "Minimal", "Nature"]
    static let liveCategories = ["Landscapes", "Forests", "Waterfalls", "Oceans", "Cities", "Space", "Abstract Motion"]
}
