import Foundation

enum ScalingMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case fill      // cover the screen, cropping overflow
    case fit       // whole image visible, matte bars
    case center    // native pixel size, centred
    case original  // keep aspect ratio, soft blurred backdrop instead of bars
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        case .center: return "Center"
        case .original: return "Original Aspect"
        }
    }
}

enum MotionStyle: String, Codable, CaseIterable, Identifiable, Hashable {
    case zoomIn, zoomOut, slowPan, horizontal, vertical, kenBurns, parallax
    var id: String { rawValue }
    var title: String {
        switch self {
        case .zoomIn: return "Subtle Zoom In"
        case .zoomOut: return "Subtle Zoom Out"
        case .slowPan: return "Slow Cinematic Pan"
        case .horizontal: return "Horizontal Motion"
        case .vertical: return "Vertical Motion"
        case .kenBurns: return "Ken Burns"
        case .parallax: return "Parallax Depth"
        }
    }
    /// Parallax needs a separated foreground layer; it is not a flat-image effect.
    var requiresLayers: Bool { self == .parallax }
}

struct MotionSettings: Codable, Hashable {
    var enabled = false
    var styles: Set<MotionStyle> = []
    /// 0...1
    var intensity: Double = 0.3
    /// 0...1 (maps to cycle duration)
    var speed: Double = 0.3
}

struct EffectSettings: Codable, Hashable {
    /// 0...1 (0–100 %)
    var blur: Double = 0
    var playbackSpeed: Double = 1
    /// CIColorControls brightness, -0.5...0.5 is the useful range
    var brightness: Double = 0
    /// 0.5...1.5
    var contrast: Double = 1
    /// 0...2
    var saturation: Double = 1
    var scaling: ScalingMode = .fill
    var motion = MotionSettings()
    var audioEnabled = false
    var volume: Double = 0.5

    init() {}

    enum CodingKeys: String, CodingKey {
        case blur, playbackSpeed, brightness, contrast, saturation, scaling, motion, audioEnabled, volume
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        blur = try c.decodeIfPresent(Double.self, forKey: .blur) ?? 0
        playbackSpeed = try c.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 1
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
        scaling = try c.decodeIfPresent(ScalingMode.self, forKey: .scaling) ?? .fill
        motion = try c.decodeIfPresent(MotionSettings.self, forKey: .motion) ?? MotionSettings()
        audioEnabled = try c.decodeIfPresent(Bool.self, forKey: .audioEnabled) ?? false
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 0.5
    }

    /// True when pixels must be processed (blur / colour adjustments).
    var needsPixelProcessing: Bool {
        blur > 0.001 || abs(brightness) > 0.001 || abs(contrast - 1) > 0.001 || abs(saturation - 1) > 0.001
    }
    var hasMotion: Bool { motion.enabled && !motion.styles.isEmpty }

    static let speedPresets: [Double] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2]
}

enum PerformanceMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case performance, balanced, batterySaver, automatic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .performance: return "Performance"
        case .balanced: return "Balanced"
        case .batterySaver: return "Battery Saver"
        case .automatic: return "Automatic"
        }
    }
    var summary: String {
        switch self {
        case .performance: return "Full quality playback and all configured effects."
        case .balanced: return "Good quality with sensible limits on frame rate and effects."
        case .batterySaver: return "Lower frame rate, simpler effects and less rendering."
        case .automatic: return "Chooses a mode from power source, Low Power Mode and thermal state."
        }
    }
}

/// What the engine is allowed to do right now. Produced by `PerformanceManager`.
struct PerformanceProfile: Equatable {
    /// nil = no cap (source frame rate)
    var maxFrameRate: Int?
    var allowPixelEffects: Bool
    var allowMotion: Bool
    /// 1.0 = native; <1 reduces composition resolution
    var renderScale: Double
    var pausePlayback: Bool
    var label: String

    static let full = PerformanceProfile(maxFrameRate: nil, allowPixelEffects: true, allowMotion: true,
                                         renderScale: 1, pausePlayback: false, label: "Performance")
}
