import Foundation
import AppKit

enum ScreenSaverError: LocalizedError {
    case bundleMissing, noContent
    var errorDescription: String? {
        switch self {
        case .bundleMissing: return "The screen saver bundle is not inside this build of MacWallpaper. Build the MacWallpaperSaver target (see BUILD_INSTRUCTIONS.md)."
        case .noContent: return "Choose at least one wallpaper for the screen saver first."
        }
    }
}

@MainActor
final class ScreenSaverManager: ObservableObject {
    @Published private(set) var isInstalled = false
    @Published private(set) var installedVersion: String?
    @Published var lastError: String?
    @Published var lastMessage: String?

    private let library: LibraryStore
    private let settings: SettingsManager

    init(library: LibraryStore, settings: SettingsManager) {
        self.library = library; self.settings = settings
        refreshStatus()
    }

    private var installedURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Screen Savers/MacWallpaperSaver.saver")
    }
    var bundledSaverURL: URL? { Bundle.main.url(forResource: "MacWallpaperSaver", withExtension: "saver") }
    var previewContentDirectory: URL { library.paths.root.appendingPathComponent("SaverPreview", isDirectory: true) }

    var compatibilityNotes: [String] {
        [
            "Screen savers run inside macOS’s legacyScreenSaver host, which sandboxes them. MacWallpaper copies the chosen content into that sandbox’s folder.",
            "Installing the saver does not change which screen saver macOS uses. Select “MacWallpaperSaver” yourself in System Settings › Screen Saver.",
            "After changing the chosen wallpapers, press “Sync Content” again.",
            "Video playback inside the legacy screen saver host can be limited or unavailable on some macOS versions; still images are the most reliable.",
            "Requires macOS 14 or later. Not verified on every macOS release – please test on your Mac."
        ]
    }

    func refreshStatus() {
        isInstalled = FileManager.default.fileExists(atPath: installedURL.path)
        installedVersion = settings.settings.screenSaver.lastInstalledVersion
    }

    func installSaver() throws {
        guard let src = bundledSaverURL else { throw ScreenSaverError.bundleMissing }
        let fm = FileManager.default
        try fm.createDirectory(at: installedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: installedURL.path) { try fm.removeItem(at: installedURL) }
        try fm.copyItem(at: src, to: installedURL)
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        settings.update { $0.screenSaver.lastInstalledVersion = v }
        try syncContent()
        refreshStatus()
        lastMessage = "Screen saver installed. Select “MacWallpaperSaver” in System Settings › Screen Saver."
    }

    func uninstallSaver() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: installedURL.path) { try fm.removeItem(at: installedURL) }
        try? fm.removeItem(at: AppPaths.screenSaverContainer)
        settings.update { $0.screenSaver.lastInstalledVersion = nil }
        refreshStatus()
        lastMessage = "Screen saver removed."
    }

    /// Writes config.json and copies referenced media for both the saver container and the in-app preview.
    func syncContent() throws {
        let s = settings.settings.screenSaver
        let items = library.items(ids: s.itemIDs).filter { !library.isMissing($0.id) }
        guard !items.isEmpty else { throw ScreenSaverError.noContent }
        var cfg = SaverConfig()
        cfg.transition = s.transition.rawValue
        cfg.intervalSeconds = s.intervalSeconds
        cfg.playbackSpeed = s.playbackSpeed
        cfg.scaling = s.scaling.rawValue
        cfg.shuffle = s.shuffle
        cfg.differentOnEachDisplay = s.differentOnEachDisplay
        cfg.muted = s.muted
        var names: [String: URL] = [:]
        for item in items {
            let name = "\(item.id.uuidString).\(item.fileExtension)"
            names[name] = library.url(for: item)
            cfg.items.append(SaverConfig.Item(fileName: name, kind: item.kind == .video ? "video" : "image"))
        }
        let data = try JSONEncoder().encode(cfg)
        for dir in [AppPaths.screenSaverContainer, previewContentDirectory] {
            try populate(dir, files: names, config: data)
        }
        lastMessage = "Screen saver content synced (\(items.count) item\(items.count == 1 ? "" : "s"))."
    }

    private func populate(_ dir: URL, files: [String: URL], config: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, src) in files {
            let dest = dir.appendingPathComponent(name)
            if fm.fileExists(atPath: dest.path) { continue }
            do { try fm.linkItem(at: src, to: dest) } catch { try fm.copyItem(at: src, to: dest) }
        }
        let keep = Set(files.keys).union(["config.json"])
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !keep.contains(f) {
            try? fm.removeItem(at: dir.appendingPathComponent(f))
        }
        try config.write(to: dir.appendingPathComponent("config.json"), options: .atomic)
    }

    func openScreenSaverSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension"), NSWorkspace.shared.open(u) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
}
