import Foundation
import AVFoundation

enum VideoExportPreset: String, CaseIterable, Identifiable {
    case hevc1080, hevc4k, h264_1080, passthrough
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hevc1080: return "HEVC 1080p (small, efficient)"
        case .hevc4k: return "HEVC 4K"
        case .h264_1080: return "H.264 1080p (most compatible)"
        case .passthrough: return "Original quality (trim only, no speed change)"
        }
    }
    var avPreset: String {
        switch self {
        case .hevc1080: return AVAssetExportPresetHEVC1920x1080
        case .hevc4k: return AVAssetExportPresetHEVC3840x2160
        case .h264_1080: return AVAssetExportPreset1920x1080
        case .passthrough: return AVAssetExportPresetPassthrough
        }
    }
    var fileType: AVFileType { self == .h264_1080 ? .mp4 : .mov }
    var ext: String { self == .h264_1080 ? "mp4" : "mov" }
}

/// Exports a trimmed / re-timed / muted copy. Observed by the editor for progress.
@MainActor
final class VideoExportJob: ObservableObject {
    @Published var progress: Double = 0
    @Published var isRunning = false
    private var session: AVAssetExportSession?
    private var timer: Timer?

    func cancel() { session?.cancelExport() }

    func run(source: URL, recipe: EditRecipe, preset: VideoExportPreset, output: URL) async throws {
        isRunning = true; progress = 0
        defer { isRunning = false; timer?.invalidate(); timer = nil }

        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard let vTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "MacWallpaper", code: 10, userInfo: [NSLocalizedDescriptionKey: "This file has no video track."])
        }
        let start = max(0, recipe.trimStart ?? 0)
        let end = min(duration, recipe.trimEnd ?? duration)
        guard end - start > 0.1 else {
            throw NSError(domain: "MacWallpaper", code: 11, userInfo: [NSLocalizedDescriptionKey: "The trimmed range is too short."])
        }
        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
        let comp = AVMutableComposition()
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "MacWallpaper", code: 12, userInfo: [NSLocalizedDescriptionKey: "Could not build the export."])
        }
        try cv.insertTimeRange(range, of: vTrack, at: .zero)
        cv.preferredTransform = try await vTrack.load(.preferredTransform)
        if !recipe.muted, let aTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try ca.insertTimeRange(range, of: aTrack, at: .zero)
        }
        let speed = min(max(recipe.speed, 0.25), 4)
        if abs(speed - 1) > 0.001 {
            let full = CMTimeRange(start: .zero, duration: range.duration)
            comp.scaleTimeRange(full, toDuration: CMTime(seconds: range.duration.seconds / speed, preferredTimescale: 600))
        }
        let chosen = (preset == .passthrough && abs(speed - 1) > 0.001) ? VideoExportPreset.hevc1080 : preset
        guard let s = AVAssetExportSession(asset: comp, presetName: chosen.avPreset) else {
            throw NSError(domain: "MacWallpaper", code: 13, userInfo: [NSLocalizedDescriptionKey: "This export preset is not available for this video."])
        }
        s.outputURL = output
        s.outputFileType = chosen.fileType
        s.shouldOptimizeForNetworkUse = false
        session = s
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.progress = Double(self?.session?.progress ?? 0) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        try? FileManager.default.removeItem(at: output)
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            s.exportAsynchronously { cont.resume() }
        }
        progress = 1
        switch s.status {
        case .completed: return
        case .cancelled: throw NSError(domain: "MacWallpaper", code: 14, userInfo: [NSLocalizedDescriptionKey: "Export cancelled."])
        default: throw s.error ?? NSError(domain: "MacWallpaper", code: 15, userInfo: [NSLocalizedDescriptionKey: "Export failed."])
        }
    }
}
