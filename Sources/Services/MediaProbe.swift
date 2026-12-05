import Foundation
import AVFoundation
import CoreMedia
import ImageIO
import UniformTypeIdentifiers

struct MediaProbeResult: Sendable {
    var kind: MediaKind
    var width: Int
    var height: Int
    var duration: Double?
    var codec: String?
    var frameRate: Double?
    var hasAudio: Bool
    var fileSize: Int64
}

enum ImportFailureReason: String, Sendable { case unsupported, corrupted, unreadable, notPlayable }

struct ImportFailure: Identifiable, Sendable, Error {
    var id = UUID()
    var url: URL
    var reason: ImportFailureReason
    var message: String
}

enum MediaProbe {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tiff", "tif", "bmp", "gif", "webp"]
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// By file extension only (used when scanning folders so unrelated files are never picked up).
    static func isSupported(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return imageExtensions.contains(ext) || videoExtensions.contains(ext)
    }

    static func probe(url: URL) async -> Result<MediaProbeResult, ImportFailure> {
        let fm = FileManager.default
        let name = url.lastPathComponent
        func fail(_ reason: ImportFailureReason, _ message: String) -> Result<MediaProbeResult, ImportFailure> {
            return .failure(ImportFailure(url: url, reason: reason, message: message))
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return fail(.unreadable, "\(name) could not be found.")
        }
        guard fm.isReadableFile(atPath: url.path) else {
            return fail(.unreadable, "\(name) cannot be read. Check the file's permissions.")
        }
        let size: Int64 = {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }()
        if size == 0 { return fail(.corrupted, "\(name) is empty.") }

        guard let kind = detectKind(url: url) else {
            return fail(.unsupported, "\(name) is not a supported image or video type.")
        }
        switch kind {
        case .image: return probeImage(url: url, size: size, failure: fail)
        case .video: return await probeVideo(url: url, size: size, failure: fail)
        }
    }

    private static func detectKind(url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
            if type.conforms(to: .image) && ext != "svg" { return .image }
        }
        return nil
    }

    private static func probeImage(url: URL, size: Int64,
                                   failure: (ImportFailureReason, String) -> Result<MediaProbeResult, ImportFailure>) -> Result<MediaProbeResult, ImportFailure> {
        let name = url.lastPathComponent
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return failure(.unsupported, "\(name) is not an image macOS can read.")
        }
        guard CGImageSourceGetCount(src) > 0 else {
            return failure(.corrupted, "\(name) contains no readable image data.")
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              var w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              var h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, w > 0, h > 0 else {
            return failure(.corrupted, "\(name) is damaged or has no valid dimensions.")
        }
        if let o = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, o >= 5 && o <= 8 { swap(&w, &h) }
        // A small decode proves the pixel data is actually readable.
        guard MediaDecoding.thumbnailImage(at: url, maxPixel: 32) != nil else {
            return failure(.corrupted, "\(name) is damaged and could not be decoded.")
        }
        return .success(MediaProbeResult(kind: .image, width: w, height: h, duration: nil, codec: nil,
                                         frameRate: nil, hasAudio: false, fileSize: size))
    }

    private static func probeVideo(url: URL, size: Int64,
                                   failure: (ImportFailureReason, String) -> Result<MediaProbeResult, ImportFailure>) async -> Result<MediaProbeResult, ImportFailure> {
        let name = url.lastPathComponent
        let asset = AVURLAsset(url: url)
        do {
            let playable = try await asset.load(.isPlayable)
            guard playable else { return failure(.notPlayable, "\(name) cannot be played on this Mac (unsupported codec or container).") }
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let track = videoTracks.first else {
                return failure(.unsupported, "\(name) has no video track.")
            }
            let naturalSize = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let nominalRate = try await track.load(.nominalFrameRate)
            let descriptions = try await track.load(.formatDescriptions)
            let durationTime = try await asset.load(.duration)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)

            let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
            let w = Int(abs(rect.width).rounded()), h = Int(abs(rect.height).rounded())
            guard w > 0, h > 0 else { return failure(.corrupted, "\(name) reports an invalid video size.") }
            let seconds = CMTimeGetSeconds(durationTime)
            var codec: String?
            if let d = descriptions.first { codec = fourCC(CMFormatDescriptionGetMediaSubType(d)) }
            return .success(MediaProbeResult(kind: .video, width: w, height: h,
                                             duration: seconds.isFinite && seconds > 0 ? seconds : nil,
                                             codec: codec, frameRate: nominalRate > 0 ? Double(nominalRate) : nil,
                                             hasAudio: !audioTracks.isEmpty, fileSize: size))
        } catch {
            return failure(.corrupted, "\(name) is damaged or unreadable (\(error.localizedDescription)).")
        }
    }

    static func fourCC(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF), UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)]
        let s = (String(bytes: bytes, encoding: .ascii) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? String(code) : s
    }
}
