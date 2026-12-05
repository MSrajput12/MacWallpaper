import Foundation
import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Shared ImageIO / AVFoundation decoding helpers used by the services layer.
enum MediaDecoding {
    /// Decodes an image file downscaled so its longest side is at most `maxPixel`, honouring EXIF orientation.
    static func thumbnailImage(at url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
    }

    /// A frame of a video at `fraction` (0...1) of its duration, upright, at most `maxPixel` on the longest side.
    static func videoFrame(at url: URL, fraction: Double, maxPixel: CGFloat) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = CMTime.positiveInfinity
        generator.requestedTimeToleranceAfter = CMTime.positiveInfinity
        var seconds: Double = 0
        if let duration = try? await asset.load(.duration) {
            let s = CMTimeGetSeconds(duration)
            if s.isFinite && s > 0 { seconds = s * fraction }
        }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        if let result = try? await generator.image(at: time) { return result.image }
        if seconds > 0, let result = try? await generator.image(at: CMTime.zero) { return result.image }
        return nil
    }

    /// Writes a JPEG (alpha is flattened onto a dark backdrop). Returns false on failure.
    static func writeJPEG(_ image: CGImage, to url: URL, quality: Double) -> Bool {
        var output: CGImage = image
        let info = image.alphaInfo
        let opaque = info == .none || info == .noneSkipFirst || info == .noneSkipLast
        if !opaque, let space = CGColorSpace(name: CGColorSpace.sRGB),
           let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                               space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            ctx.setFillColor(CGColor(gray: 0.15, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            if let flat = ctx.makeImage() { output = flat }
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, output, props as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }
}

/// Two-level thumbnail cache: NSCache in memory, JPEG files under `AppPaths.thumbnails`.
final class ThumbnailCache: ObservableObject {
    private let paths: AppPaths
    private let memory = NSCache<NSString, NSImage>()
    private let lock = NSLock()
    private var inflight: [String: Task<URL?, Never>] = [:]
    private var knownKeys: Set<String> = []

    init(paths: AppPaths) {
        self.paths = paths
        memory.countLimit = 300
        memory.totalCostLimit = 256 * 1024 * 1024
    }

    // MARK: Public API

    /// Safe to call from SwiftUI `.task`. Concurrent calls for the same item/size share one render.
    func thumbnail(for item: WallpaperItem, url: URL, maxPixel: CGFloat) async -> NSImage? {
        let pixel = max(16, Int(maxPixel.rounded()))
        let key = "\(item.id.uuidString)-\(pixel)"
        if let cached = memory.object(forKey: key as NSString) { return cached }

        let diskURL = paths.thumbnails.appendingPathComponent(key + ".jpg")
        let task = joinOrStart(key: key, kind: item.kind, source: url, dest: diskURL, maxPixel: pixel)
        let produced: URL? = await task.value
        finish(key: key)
        guard let file = produced, let image = NSImage(contentsOf: file) else { return nil }
        memory.setObject(image, forKey: key as NSString, cost: Self.cost(of: image))
        return image
    }

    func invalidate(_ id: UUID) {
        let prefix = id.uuidString + "-"
        let keys: [String] = removeKnownKeys(withPrefix: prefix)
        for key in keys {
            memory.removeObject(forKey: key as NSString)
            try? FileManager.default.removeItem(at: paths.thumbnails.appendingPathComponent(key + ".jpg"))
        }
        // Also catch thumbnails from earlier sessions that are not in `knownKeys`.
        if let files = try? FileManager.default.contentsOfDirectory(at: paths.thumbnails, includingPropertiesForKeys: nil) {
            for f in files where f.lastPathComponent.hasPrefix(prefix) {
                let key = f.deletingPathExtension().lastPathComponent
                memory.removeObject(forKey: key as NSString)
                try? FileManager.default.removeItem(at: f)
            }
        }
    }

    func clearDiskCache() throws {
        memory.removeAllObjects()
        lock.lock(); knownKeys.removeAll(); lock.unlock()
        let fm = FileManager.default
        guard fm.fileExists(atPath: paths.thumbnails.path) else { return }
        let files = try fm.contentsOfDirectory(at: paths.thumbnails, includingPropertiesForKeys: nil)
        for f in files { try fm.removeItem(at: f) }
    }

    func diskUsage() -> Int64 {
        guard let e = FileManager.default.enumerator(at: paths.thumbnails, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let u as URL in e {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
        }
        return total
    }

    // MARK: Synchronous bookkeeping (kept out of async functions because of NSLock)

    private func joinOrStart(key: String, kind: MediaKind, source: URL, dest: URL, maxPixel: Int) -> Task<URL?, Never> {
        lock.lock()
        defer { lock.unlock() }
        if let existing = inflight[key] { return existing }
        let t = Task.detached(priority: .utility) { () -> URL? in
            return await ThumbnailCache.render(kind: kind, source: source, dest: dest, maxPixel: maxPixel)
        }
        inflight[key] = t
        knownKeys.insert(key)
        return t
    }

    private func finish(key: String) {
        lock.lock()
        inflight[key] = nil
        lock.unlock()
    }

    private func removeKnownKeys(withPrefix prefix: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let matches = knownKeys.filter { $0.hasPrefix(prefix) }
        for k in matches { knownKeys.remove(k); inflight[k]?.cancel(); inflight[k] = nil }
        return Array(matches)
    }

    private static func cost(of image: NSImage) -> Int {
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return rep.pixelsWide * rep.pixelsHigh * 4
        }
        return Int(image.size.width * image.size.height * 4)
    }

    // MARK: Rendering (off the main thread)

    private static func render(kind: MediaKind, source: URL, dest: URL, maxPixel: Int) async -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return nil }
        if fm.fileExists(atPath: dest.path), !isStale(thumbnail: dest, source: source) { return dest }
        try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)

        var image: CGImage?
        switch kind {
        case .image:
            image = MediaDecoding.thumbnailImage(at: source, maxPixel: maxPixel)
        case .video:
            image = await MediaDecoding.videoFrame(at: source, fraction: 0.1, maxPixel: CGFloat(maxPixel))
        }
        guard let cg = image else { return nil }
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(".tmp-\(UUID().uuidString).jpg")
        guard MediaDecoding.writeJPEG(cg, to: tmp, quality: 0.85) else { try? fm.removeItem(at: tmp); return nil }
        if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
        do { try fm.moveItem(at: tmp, to: dest) } catch { try? fm.removeItem(at: tmp); return nil }
        return dest
    }

    private static func isStale(thumbnail: URL, source: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let t = try? thumbnail.resourceValues(forKeys: keys).contentModificationDate,
              let s = try? source.resourceValues(forKeys: keys).contentModificationDate else { return false }
        return s > t
    }
}
