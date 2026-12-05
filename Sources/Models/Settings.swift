import Foundation

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum AccentChoice: String, Codable, CaseIterable, Identifiable {
    case system, wallpaper, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "System"
        case .wallpaper: return "From Wallpaper"
        case .custom: return "Custom"
        }
    }
}

enum PlaybackQuality: String, Codable, CaseIterable, Identifiable {
    case auto, high, efficient
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .high: return "High"
        case .efficient: return "Efficient"
        }
    }
}

struct AppSettings: Codable, Equatable {
    // General
    var restoreLastWallpaper = true
    var startLiveWallpaperAutomatically = true
    var defaultScaling: ScalingMode = .fill
    var showWindowAtLaunch = true
    var hasSeenWelcome = false
    // Appearance
    var appearance: AppearanceMode = .system
    var accentChoice: AccentChoice = .system
    var customAccentHex: String = "#7A5CFF"
    var useWallpaperColorsInApp = true
    // Live wallpaper
    var defaultPlaybackSpeed: Double = 1
    var loopPlayback = true
    var defaultBlur: Double = 0
    var defaultMotionEnabled = false
    var playbackQuality: PlaybackQuality = .auto
    // Performance
    var performanceMode: PerformanceMode = .automatic
    var batteryFrameRate: Int = 15
    var balancedFrameRate: Int = 30
    var pauseLiveOnBattery = false
    var pauseWhenFullscreenAppActive = true
    var reduceWhenObscured = true
    var pauseWhenSleeping = true
    // Features
    var wotd = WOTDSettings()
    var ambient = AmbientSettings()
    var screenSaver = ScreenSaverSettings()
    var visualDuplicateThreshold: Int = 6
    var commitStillWallpaperOnQuit = true

    init() {}

    // Tolerant decoding: every key optional, defaults fill the gaps.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: Keys.self)
        func get<T: Decodable>(_ k: Keys, _ keyPath: WritableKeyPath<AppSettings, T>) {
            if let v = try? c.decodeIfPresent(T.self, forKey: k) { self[keyPath: keyPath] = v }
        }
        get(.restoreLastWallpaper, \.restoreLastWallpaper)
        get(.startLiveWallpaperAutomatically, \.startLiveWallpaperAutomatically)
        get(.defaultScaling, \.defaultScaling)
        get(.showWindowAtLaunch, \.showWindowAtLaunch)
        get(.hasSeenWelcome, \.hasSeenWelcome)
        get(.appearance, \.appearance)
        get(.accentChoice, \.accentChoice)
        get(.customAccentHex, \.customAccentHex)
        get(.useWallpaperColorsInApp, \.useWallpaperColorsInApp)
        get(.defaultPlaybackSpeed, \.defaultPlaybackSpeed)
        get(.loopPlayback, \.loopPlayback)
        get(.defaultBlur, \.defaultBlur)
        get(.defaultMotionEnabled, \.defaultMotionEnabled)
        get(.playbackQuality, \.playbackQuality)
        get(.performanceMode, \.performanceMode)
        get(.batteryFrameRate, \.batteryFrameRate)
        get(.balancedFrameRate, \.balancedFrameRate)
        get(.pauseLiveOnBattery, \.pauseLiveOnBattery)
        get(.pauseWhenFullscreenAppActive, \.pauseWhenFullscreenAppActive)
        get(.reduceWhenObscured, \.reduceWhenObscured)
        get(.pauseWhenSleeping, \.pauseWhenSleeping)
        get(.wotd, \.wotd)
        get(.ambient, \.ambient)
        get(.screenSaver, \.screenSaver)
        get(.visualDuplicateThreshold, \.visualDuplicateThreshold)
        get(.commitStillWallpaperOnQuit, \.commitStillWallpaperOnQuit)
    }

    private enum Keys: String, CodingKey {
        case restoreLastWallpaper, startLiveWallpaperAutomatically, defaultScaling, showWindowAtLaunch, hasSeenWelcome
        case appearance, accentChoice, customAccentHex, useWallpaperColorsInApp
        case defaultPlaybackSpeed, loopPlayback, defaultBlur, defaultMotionEnabled, playbackQuality
        case performanceMode, batteryFrameRate, balancedFrameRate, pauseLiveOnBattery
        case pauseWhenFullscreenAppActive, reduceWhenObscured, pauseWhenSleeping
        case wotd, ambient, screenSaver, visualDuplicateThreshold, commitStillWallpaperOnQuit
    }

    /// Effects a freshly applied wallpaper starts with.
    var defaultEffects: EffectSettings {
        var e = EffectSettings()
        e.playbackSpeed = defaultPlaybackSpeed
        e.blur = defaultBlur
        e.scaling = defaultScaling
        e.motion.enabled = defaultMotionEnabled
        if defaultMotionEnabled { e.motion.styles = [.kenBurns] }
        return e
    }
}
