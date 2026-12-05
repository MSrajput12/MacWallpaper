import Foundation

/// Current on-disk schema. History:
///  1 – library + collections + settings (core app)
///  2 – adds hashes, palettes, usage stats, playlists, dynamic sets, profiles, per-display assignments,
///      ambient sounds, screensaver and WOTD state.
enum Schema {
    static let current = 2
}

struct DisplayRecord: Codable, Hashable {
    var id: String
    var name: String
    var lastSeen: Date
}

struct ActiveState: Codable, Equatable {
    var source: ActiveSource = .none
    /// true = one wallpaper duplicated on every display
    var mirrorAllDisplays = true
    var defaultAssignment: DisplayAssignment?
    var perDisplay: [String: DisplayAssignment] = [:]
    var livePausedByUser = false
}

struct LibraryData: Codable {
    var schemaVersion = Schema.current
    var items: [WallpaperItem] = []
    var collections: [WallpaperCollection] = []
    var customCategories: [String] = []
    var ambientSounds: [AmbientSound] = []
    var builtInsGenerated = false

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        items = try c.decodeIfPresent([WallpaperItem].self, forKey: .items) ?? []
        collections = try c.decodeIfPresent([WallpaperCollection].self, forKey: .collections) ?? []
        customCategories = try c.decodeIfPresent([String].self, forKey: .customCategories) ?? []
        ambientSounds = try c.decodeIfPresent([AmbientSound].self, forKey: .ambientSounds) ?? []
        builtInsGenerated = try c.decodeIfPresent(Bool.self, forKey: .builtInsGenerated) ?? false
    }
}

struct StateData: Codable {
    var schemaVersion = Schema.current
    var active = ActiveState()
    var playlists: [Playlist] = []
    var playlistRuntime: [UUID: PlaylistRuntime] = [:]
    var playlistRules: [PlaylistScheduleRule] = []
    var activePlaylistID: UUID?
    var dynamicSets: [DynamicWallpaperSet] = []
    var profiles: [WallpaperProfile] = []
    var activeProfileID: UUID?
    var wotd = WOTDState()
    var knownDisplays: [String: DisplayRecord] = [:]

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        active = try c.decodeIfPresent(ActiveState.self, forKey: .active) ?? ActiveState()
        playlists = try c.decodeIfPresent([Playlist].self, forKey: .playlists) ?? []
        playlistRuntime = try c.decodeIfPresent([UUID: PlaylistRuntime].self, forKey: .playlistRuntime) ?? [:]
        playlistRules = try c.decodeIfPresent([PlaylistScheduleRule].self, forKey: .playlistRules) ?? []
        activePlaylistID = try c.decodeIfPresent(UUID.self, forKey: .activePlaylistID)
        dynamicSets = try c.decodeIfPresent([DynamicWallpaperSet].self, forKey: .dynamicSets) ?? []
        profiles = try c.decodeIfPresent([WallpaperProfile].self, forKey: .profiles) ?? []
        activeProfileID = try c.decodeIfPresent(UUID.self, forKey: .activeProfileID)
        wotd = try c.decodeIfPresent(WOTDState.self, forKey: .wotd) ?? WOTDState()
        knownDisplays = try c.decodeIfPresent([String: DisplayRecord].self, forKey: .knownDisplays) ?? [:]
    }
}
