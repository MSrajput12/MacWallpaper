import Foundation

/// All on-disk locations. Everything lives under
/// `~/Library/Application Support/MacWallpaper` – nothing is stored in temp directories.
struct AppPaths {
    let root: URL

    static let appFolderName = "MacWallpaper"

    static var standard: AppPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AppPaths(root: base.appendingPathComponent(appFolderName, isDirectory: true))
    }

    var media: URL { root.appendingPathComponent("Media", isDirectory: true) }
    var edits: URL { root.appendingPathComponent("Edits", isDirectory: true) }
    var layers: URL { root.appendingPathComponent("Layers", isDirectory: true) }
    var audio: URL { root.appendingPathComponent("Audio", isDirectory: true) }
    var thumbnails: URL { root.appendingPathComponent("Thumbnails", isDirectory: true) }
    var baked: URL { root.appendingPathComponent("BakedWallpapers", isDirectory: true) }
    var removed: URL { root.appendingPathComponent("RemovedFromLibrary", isDirectory: true) }
    var exports: URL { root.appendingPathComponent("Exports", isDirectory: true) }
    var backups: URL { root.appendingPathComponent("Backups", isDirectory: true) }

    var libraryFile: URL { root.appendingPathComponent("library.json") }
    var stateFile: URL { root.appendingPathComponent("state.json") }
    var settingsFile: URL { root.appendingPathComponent("settings.json") }

    /// Shared location read by the screen saver bundle (see ScreenSaverManager).
    static var screenSaverContainer: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/Library/Application Support/MacWallpaperSaver", isDirectory: true)
    }

    func prepare() throws {
        let fm = FileManager.default
        for dir in [root, media, edits, layers, audio, thumbnails, baked, removed, exports, backups] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Resolve where a wallpaper's file lives (originals are copied to `media`, edited exports to `edits`).
    func url(for item: WallpaperItem) -> URL {
        let inEdits = edits.appendingPathComponent(item.storedFileName)
        if item.derivedFrom != nil, FileManager.default.fileExists(atPath: inEdits.path) { return inEdits }
        return media.appendingPathComponent(item.storedFileName)
    }

    func url(for sound: AmbientSound) -> URL { audio.appendingPathComponent(sound.storedFileName) }

    func layerURL(for item: WallpaperItem) -> URL? {
        guard let n = item.parallaxLayerFileName else { return nil }
        let u = layers.appendingPathComponent(n)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Total bytes used below `root`.
    func usedStorage() -> Int64 {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let u as URL in e {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
        }
        return total
    }
}
