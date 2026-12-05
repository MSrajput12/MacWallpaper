import Foundation

/// Self-contained configuration shared between the app (writer) and the screen saver (reader).
/// Deliberately independent of any app type so the saver bundle stays small.
struct SaverConfig: Codable, Equatable {
    struct Item: Codable, Equatable {
        var fileName: String
        var kind: String          // "image" or "video"
        var isVideo: Bool { kind == "video" }
    }

    enum Transition: String {
        case crossfade, fadeThroughBlack, slide, none
    }

    enum Scaling: String {
        case fill, fit, center, original
    }

    static let configFileName = "config.json"
    static let minInterval = 3.0
    static let maxInterval = 3600.0

    var items: [Item] = []
    var transition: String = "crossfade"
    var intervalSeconds: Double = 30
    var playbackSpeed: Double = 1
    var scaling: String = "fill"
    var shuffle: Bool = true
    var differentOnEachDisplay: Bool = false
    var muted: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decodeIfPresent([Item].self, forKey: .items)) ?? []
        transition = (try? c.decodeIfPresent(String.self, forKey: .transition)) ?? transition
        intervalSeconds = (try? c.decodeIfPresent(Double.self, forKey: .intervalSeconds)) ?? intervalSeconds
        playbackSpeed = (try? c.decodeIfPresent(Double.self, forKey: .playbackSpeed)) ?? playbackSpeed
        scaling = (try? c.decodeIfPresent(String.self, forKey: .scaling)) ?? scaling
        shuffle = (try? c.decodeIfPresent(Bool.self, forKey: .shuffle)) ?? shuffle
        differentOnEachDisplay = (try? c.decodeIfPresent(Bool.self, forKey: .differentOnEachDisplay)) ?? differentOnEachDisplay
        muted = (try? c.decodeIfPresent(Bool.self, forKey: .muted)) ?? muted
    }

    private enum CodingKeys: String, CodingKey {
        case items, transition, intervalSeconds, playbackSpeed, scaling, shuffle, differentOnEachDisplay, muted
    }

    var transitionKind: Transition { Transition(rawValue: transition) ?? .crossfade }
    var scalingKind: Scaling { Scaling(rawValue: scaling) ?? .fill }

    /// Interval and speed clamped to values the saver supports.
    var effectiveInterval: Double { min(max(intervalSeconds, Self.minInterval), Self.maxInterval) }
    var effectiveSpeed: Double { min(max(playbackSpeed, 0.25), 2) }

    static func load(from directory: URL) -> SaverConfig? {
        let url = directory.appendingPathComponent(configFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SaverConfig.self, from: data)
    }

    func write(to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: directory.appendingPathComponent(Self.configFileName), options: .atomic)
    }
}

/// Pure ordering helpers for the saver's slideshow (unit tested).
enum SaverSequence {
    /// A play order covering every index exactly once. Shuffled when requested, otherwise rotated by `offset`.
    static func order(count: Int, shuffle: Bool, offset: Int = 0) -> [Int] {
        guard count > 0 else { return [] }
        if shuffle { return Array(0..<count).shuffled() }
        let start = ((offset % count) + count) % count
        return (0..<count).map { ($0 + start) % count }
    }

    static func nextPosition(after position: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (position + 1) % count
    }
}
