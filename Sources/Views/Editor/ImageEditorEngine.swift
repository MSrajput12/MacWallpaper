import Foundation
import CoreImage
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Non-destructive image pipeline: the recipe is applied to a decoded copy; originals are never modified.
enum ImageEditorEngine {
    /// Largest centred crop with the given aspect (w/h) inside an image of `imageAspect`, as a normalised rect (top-left origin).
    static func cropRect(aspect: Double, imageAspect: Double, zoom: Double, centerX: Double, centerY: Double) -> CGRect {
        var w = 1.0, h = 1.0
        if aspect > imageAspect { h = imageAspect / aspect } else { w = aspect / imageAspect }
        let z = max(1, zoom)
        w /= z; h /= z
        let x = min(max(centerX - w / 2, 0), 1 - w)
        let y = min(max(centerY - h / 2, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    static func render(source: CGImage, recipe: EditRecipe) -> CGImage? {
        var ci = CIImage(cgImage: source)
        func normalize(_ img: CIImage) -> CIImage { img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)) }

        if recipe.flipHorizontal { ci = normalize(ci.transformed(by: CGAffineTransform(scaleX: -1, y: 1))) }
        if recipe.flipVertical { ci = normalize(ci.transformed(by: CGAffineTransform(scaleX: 1, y: -1))) }
        let turns = ((recipe.rotationQuarterTurns % 4) + 4) % 4
        if turns != 0 { ci = normalize(ci.transformed(by: CGAffineTransform(rotationAngle: -CGFloat(turns) * .pi / 2))) }

        if let r = recipe.cropRect {
            let W = ci.extent.width, H = ci.extent.height
            let rect = CGRect(x: r.minX * W, y: (1 - r.minY - r.height) * H, width: r.width * W, height: r.height * H).integral
            if rect.width > 1, rect.height > 1 { ci = normalize(ci.cropped(to: rect)) }
        }
        ci = EffectsPipeline.apply(brightness: recipe.brightness, contrast: recipe.contrast, saturation: recipe.saturation, blur: recipe.blur, to: ci)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return EffectsPipeline.ciContext.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: cs)
    }

    enum ExportFormat: String, CaseIterable, Identifiable {
        case png, jpeg, heic
        var id: String { rawValue }
        var ext: String { self == .jpeg ? "jpg" : rawValue }
        var utType: UTType { self == .png ? .png : (self == .jpeg ? .jpeg : .heic) }
    }

    static func write(_ image: CGImage, to url: URL, format: ExportFormat, quality: Double = 0.92) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, format.utType.identifier as CFString, 1, nil) else {
            throw NSError(domain: "MacWallpaper", code: 1, userInfo: [NSLocalizedDescriptionKey: "This Mac cannot encode \(format.rawValue.uppercased()) images."])
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "MacWallpaper", code: 2, userInfo: [NSLocalizedDescriptionKey: "The edited image could not be written."])
        }
    }
}
