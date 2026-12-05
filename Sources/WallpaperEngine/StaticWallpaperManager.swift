import AppKit
import CryptoKit

enum StaticWallpaperError: LocalizedError {
    case fileMissing(String)
    case renderFailed
    case setFailed(String)
    var errorDescription: String? {
        switch self {
        case .fileMissing(let n): return "The file for “\(n)” is missing. Locate it or re-import the wallpaper."
        case .renderFailed: return "The wallpaper image could not be prepared for this display."
        case .setFailed(let m): return "macOS refused to set the desktop picture: \(m)"
        }
    }
}

/// Sets real system desktop pictures with `NSWorkspace.setDesktopImageURL` (public API).
/// Original files are used directly when no processing is needed; otherwise a baked copy is written
/// to `BakedWallpapers` so imported originals are never touched.
@MainActor
final class StaticWallpaperManager {
    private let paths: AppPaths

    init(paths: AppPaths) { self.paths = paths }

    func apply(item: WallpaperItem, url: URL, effects: EffectSettings, screen: NSScreen, display: DisplayInfo) async throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw StaticWallpaperError.fileMissing(item.name) }
        let fileToSet: URL
        let scalingOptions: [NSWorkspace.DesktopImageOptionKey: Any]
        if !effects.needsPixelProcessing && effects.scaling == .fill {
            fileToSet = url
            scalingOptions = [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true]
        } else {
            fileToSet = try await bake(item: item, url: url, effects: effects, display: display)
            scalingOptions = [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true]
        }
        do {
            try NSWorkspace.shared.setDesktopImageURL(fileToSet, for: screen, options: scalingOptions)
        } catch {
            throw StaticWallpaperError.setFailed(error.localizedDescription)
        }
    }

    /// Renders the final bitmap at the display's pixel size (aspect-correct for every monitor).
    private func bake(item: WallpaperItem, url: URL, effects: EffectSettings, display: DisplayInfo) async throws -> URL {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let canvas = CGSize(width: min(display.pixelSize.width, 7680), height: min(display.pixelSize.height, 4320))
        let keySource = "\(item.id)|\(mtime)|\(Int(canvas.width))x\(Int(canvas.height))|\(effects.scaling.rawValue)|\(effects.blur)|\(effects.brightness)|\(effects.contrast)|\(effects.saturation)"
        let digest = SHA256.hash(data: Data(keySource.utf8)).map { String(format: "%02x", $0) }.joined().prefix(24)
        let out = paths.baked.appendingPathComponent("\(digest).jpg")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        let matte = item.palette?.background
        let dir = paths.baked
        let fx = effects
        try await Task.detached(priority: .userInitiated) {
            guard let src = ImageLoader.cgImage(at: url, maxPixel: Int(max(canvas.width, canvas.height))),
                  let img = ImageComposer.compose(source: src, canvas: canvas, effects: fx, matte: matte) else {
                throw StaticWallpaperError.renderFailed
            }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let rep = NSBitmapImageRep(cgImage: img)
            guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.94]) else {
                throw StaticWallpaperError.renderFailed
            }
            try data.write(to: out, options: .atomic)
        }.value
        pruneBakedCache(keeping: out)
        return out
    }

    /// Keep the most recent ~24 baked files.
    private func pruneBakedCache(keeping: URL) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: paths.baked, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        for old in sorted.dropFirst(24) where old != keeping { try? fm.removeItem(at: old) }
    }
}
