import Foundation

/// Reads/writes one Codable value as JSON with atomic writes, a rolling backup and
/// corruption quarantine. A corrupt file is renamed (never deleted) and defaults are used.
final class PersistentStore<Value: Codable> {
    let url: URL
    let backupDirectory: URL
    private let queue = DispatchQueue(label: "MacWallpaper.PersistentStore.\(UUID().uuidString)")
    private(set) var loadWarning: String?

    init(url: URL, backupDirectory: URL) {
        self.url = url
        self.backupDirectory = backupDirectory
    }

    private static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// Returns nil when the file does not exist yet. Throws nothing: corruption is quarantined.
    func load() -> Value? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try Self.makeDecoder().decode(Value.self, from: data)
        } catch {
            quarantine(reason: error)
            // Try the newest backup before giving up.
            return loadNewestBackup()
        }
    }

    private func quarantine(reason: Error) {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let dest = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).corrupt-\(stamp)")
        try? fm.moveItem(at: url, to: dest)
        loadWarning = "\(url.lastPathComponent) could not be read (\(reason.localizedDescription)). The damaged file was kept as \(dest.lastPathComponent)."
    }

    private func loadNewestBackup() -> Value? {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil) else { return nil }
        let prefix = url.deletingPathExtension().lastPathComponent + "-"
        let candidates = files.filter { $0.lastPathComponent.hasPrefix(prefix) }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for c in candidates {
            if let data = try? Data(contentsOf: c), let v = try? Self.makeDecoder().decode(Value.self, from: data) {
                loadWarning = (loadWarning ?? "") + " Restored from backup \(c.lastPathComponent)."
                return v
            }
        }
        return nil
    }

    /// Encodes on the caller's thread, writes on a background queue.
    func save(_ value: Value, makeBackup: Bool = false) {
        guard let data = try? Self.makeEncoder().encode(value) else { return }
        let target = url, backupDir = backupDirectory
        queue.async {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target, options: .atomic)
                if makeBackup {
                    try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
                    let stamp = Int(Date().timeIntervalSince1970)
                    let name = target.deletingPathExtension().lastPathComponent + "-\(stamp).json"
                    try data.write(to: backupDir.appendingPathComponent(name), options: .atomic)
                    Self.pruneBackups(in: backupDir, prefix: target.deletingPathExtension().lastPathComponent + "-", keep: 5)
                }
            } catch {
                NSLog("MacWallpaper: failed to save \(target.lastPathComponent): \(error)")
            }
        }
    }

    /// Blocks until queued writes finished (used on quit / sleep).
    func flush() { queue.sync {} }

    private static func pruneBackups(in dir: URL, prefix: String, keep: Int) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        let mine = files.filter { $0.lastPathComponent.hasPrefix(prefix) }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in mine.dropFirst(keep) { try? fm.removeItem(at: old) }
    }
}
