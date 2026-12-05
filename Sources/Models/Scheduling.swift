import Foundation

// MARK: - Sources & targets

enum ActiveSource: Codable, Hashable {
    case none
    case item(UUID)
    case playlist(UUID)
    case dynamic(UUID)
    case wallpaperOfTheDay
}

enum DisplayTarget: Codable, Hashable {
    case all
    case display(String)   // DisplayInfo.id
}

struct DisplayAssignment: Codable, Hashable {
    var itemID: UUID
    var effects: EffectSettings
}

struct GeoLocation: Codable, Hashable {
    var latitude: Double
    var longitude: Double
    var name: String?
}

// MARK: - Dynamic (time of day) wallpapers

enum DynamicTrigger: Codable, Hashable {
    case clock(minute: Int)              // minutes after local midnight
    case sunrise(offsetMinutes: Int)
    case sunset(offsetMinutes: Int)
}

struct DynamicEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var itemID: UUID
    var label: String
    var trigger: DynamicTrigger
}

struct DynamicWallpaperSet: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var entries: [DynamicEntry] = []
    var transitionSeconds: Double = 3
    var location: GeoLocation?
    var createdAt = Date()
}

// MARK: - Playlists

enum PlaylistOrder: String, Codable, CaseIterable, Identifiable, Hashable {
    case sequential, shuffle
    var id: String { rawValue }
    var title: String { self == .sequential ? "Sequential" : "Shuffle" }
}

enum PlaylistRepeat: String, Codable, CaseIterable, Identifiable, Hashable {
    case playlist, singleItem, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .playlist: return "Repeat Playlist"
        case .singleItem: return "Repeat Current Wallpaper"
        case .off: return "Play Once"
        }
    }
}

struct Playlist: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var itemIDs: [UUID] = []
    var order: PlaylistOrder = .sequential
    var repeatMode: PlaylistRepeat = .playlist
    var intervalSeconds: Double = 900
    var transitionSeconds: Double = 2
    var createdAt = Date()

    static let intervalPresets: [(title: String, seconds: Double)] = [
        ("Every 5 minutes", 300), ("Every 15 minutes", 900), ("Every 30 minutes", 1800),
        ("Every hour", 3600), ("Every 3 hours", 10800), ("Every 6 hours", 21600), ("Daily", 86400)
    ]
}

/// Persisted so a playlist continues where it was after relaunch.
struct PlaylistRuntime: Codable, Hashable {
    var currentIndex: Int = 0
    var shuffleOrder: [UUID] = []
    var nextFire: Date?
    var isPaused = false
    var remainingWhenPaused: Double?
}

struct PlaylistScheduleRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var playlistID: UUID
    /// Calendar weekday numbers (1 = Sunday … 7 = Saturday). Empty = every day.
    var weekdays: Set<Int> = []
    var startMinute: Int = 0
    var endMinute: Int = 1440
    var isEnabled = true
}

// MARK: - Profiles

struct WallpaperProfile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var symbol: String = "person.crop.circle"
    var source: ActiveSource = .none
    var mirrorAllDisplays = true
    var defaultAssignment: DisplayAssignment?
    var perDisplay: [String: DisplayAssignment] = [:]
    var ambientSoundID: UUID?
    var ambientEnabled = false
    var performanceMode: PerformanceMode?
    var createdAt = Date()

    static let suggestedNames: [(String, String)] = [
        ("Work", "briefcase"), ("Personal", "house"), ("Gaming", "gamecontroller"), ("Relax", "leaf"),
        ("Study", "book"), ("Night", "moon.stars"), ("Travel", "airplane")
    ]
}

// MARK: - Wallpaper of the Day

enum WOTDSource: Codable, Hashable {
    case library
    case favorites
    case collection(UUID)
    case manual
}

struct WOTDSettings: Codable, Hashable {
    var isEnabled = false
    var source: WOTDSource = .library
    var applyAutomatically = false
    var manualItemID: UUID?
}

struct WOTDState: Codable, Hashable {
    /// yyyy-MM-dd in the local calendar
    var dayKey: String = ""
    var history: [UUID] = []
    var index: Int = 0
}

// MARK: - Ambient

struct AmbientSettings: Codable, Hashable {
    var isEnabled = false          // OFF by default
    var activeSoundID: UUID?
    var volume: Double = 0.5
    var loop = true
    var fadeEnabled = true
    var fadeSeconds: Double = 2
}

// MARK: - Screen saver

enum SaverTransition: String, Codable, CaseIterable, Identifiable, Hashable {
    case crossfade, fadeThroughBlack, slide, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .crossfade: return "Cross Fade"
        case .fadeThroughBlack: return "Fade Through Black"
        case .slide: return "Slide"
        case .none: return "None"
        }
    }
}

struct ScreenSaverSettings: Codable, Hashable {
    var itemIDs: [UUID] = []
    var transition: SaverTransition = .crossfade
    var intervalSeconds: Double = 30
    var playbackSpeed: Double = 1
    var scaling: ScalingMode = .fill
    var shuffle = true
    var differentOnEachDisplay = false
    var muted = true
    var lastInstalledVersion: String?
}
