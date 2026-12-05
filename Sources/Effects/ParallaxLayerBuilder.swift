import Foundation
import Vision
import CoreImage
import AppKit

enum ParallaxError: LocalizedError {
    case notAnImage, loadFailed, noForeground, writeFailed
    var errorDescription: String? {
        switch self {
        case .notAnImage: return "Parallax depth layers can only be generated for still images."
        case .loadFailed: return "The image could not be read."
        case .noForeground: return "No distinct foreground subject was found in this image, so there is nothing to separate. Parallax needs a foreground subject."
        case .writeFailed: return "The depth layer could not be saved."
        }
    }
}

/// Separates a foreground subject from the image using Vision's foreground-instance mask (macOS 14+).
/// The original image is never modified; the cut-out PNG is stored in `AppPaths.layers`.
enum ParallaxLayerBuilder {
    static func generate(for item: WallpaperItem, paths: AppPaths) async throws -> String {
        guard item.kind == .image else { throw ParallaxError.notAnImage }
        let source = paths.url(for: item)
        let outURL = paths.layers.appendingPathComponent("\(item.id.uuidString)-foreground.png")
        return try await Task.detached(priority: .userInitiated) { () -> String in
            guard let cg = ImageLoader.cgImage(at: source, maxPixel: 3840) else { throw ParallaxError.loadFailed }
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let obs = request.results?.first, !obs.allInstances.isEmpty else { throw ParallaxError.noForeground }
            let buffer = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: false)
            let ci = CIImage(cvPixelBuffer: buffer)
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let data = EffectsPipeline.ciContext.pngRepresentation(of: ci, format: .RGBA8, colorSpace: cs, options: [:]) else {
                throw ParallaxError.writeFailed
            }
            try FileManager.default.createDirectory(at: paths.layers, withIntermediateDirectories: true)
            try data.write(to: outURL, options: .atomic)
            return outURL.lastPathComponent
        }.value
    }
}
