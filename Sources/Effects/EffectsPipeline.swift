import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import ImageIO
import AppKit

/// GPU-backed (Core Image / Metal) pixel effects shared by images, video frames, previews and the editor.
enum EffectsPipeline {
    static let ciContext: CIContext = CIContext(options: [.cacheIntermediates: false])

    /// 100 % blur = 2.5 % of the long side (≈48 px on a 1920 px wide image).
    static func blurRadius(for blur: Double, extent: CGRect) -> Double {
        max(0, blur) * 0.025 * Double(max(extent.width, extent.height))
    }

    /// Applies colour adjustments then blur. Extent of the result equals the input extent.
    static func apply(_ e: EffectSettings, to image: CIImage) -> CIImage {
        var out = image
        let extent = image.extent
        if abs(e.brightness) > 0.001 || abs(e.contrast - 1) > 0.001 || abs(e.saturation - 1) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = out
            f.brightness = Float(e.brightness)
            f.contrast = Float(e.contrast)
            f.saturation = Float(e.saturation)
            if let o = f.outputImage { out = o }
        }
        if e.blur > 0.001 {
            let f = CIFilter.gaussianBlur()
            f.inputImage = out.clampedToExtent()
            f.radius = Float(blurRadius(for: e.blur, extent: extent))
            if let o = f.outputImage { out = o.cropped(to: extent) }
        }
        return out
    }

    /// Colour/blur only variant used by the editor with explicit values.
    static func apply(brightness: Double, contrast: Double, saturation: Double, blur: Double, to image: CIImage) -> CIImage {
        var e = EffectSettings()
        e.brightness = brightness; e.contrast = contrast; e.saturation = saturation; e.blur = blur
        return apply(e, to: image)
    }
}

enum ImageLoader {
    /// Loads an image with EXIF orientation applied. `maxPixel` limits the long side (downsampling at decode time).
    static func cgImage(at url: URL, maxPixel: Int? = nil) -> CGImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts as CFDictionary) else { return nil }
        let limit = maxPixel ?? 16384
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
    }
}

/// Renders the final bitmap for a given canvas, honouring scaling mode and pixel effects.
enum ImageComposer {
    static func compose(source: CGImage, canvas: CGSize, effects: EffectSettings, matte: ColorSwatch?,
                        transparentBackground: Bool = false) -> CGImage? {
        let cw = max(1, canvas.width.rounded()), ch = max(1, canvas.height.rounded())
        let canvasRect = CGRect(x: 0, y: 0, width: cw, height: ch)
        let iw = CGFloat(source.width), ih = CGFloat(source.height)
        guard iw > 0, ih > 0 else { return nil }
        let base = CIImage(cgImage: source)

        func placed(scale s: CGFloat) -> CIImage {
            let sw = iw * s, sh = ih * s
            let t = CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: (cw - sw) / 2, y: (ch - sh) / 2))
            return base.transformed(by: t, highQualityDownsample: true)
        }

        let matteColor: CIColor = {
            let m = matte ?? ColorSwatch(r: 0, g: 0, b: 0)
            return CIColor(red: CGFloat(m.r), green: CGFloat(m.g), blue: CGFloat(m.b), alpha: 1)
        }()
        let background: CIImage = transparentBackground
            ? CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: canvasRect)
            : CIImage(color: matteColor).cropped(to: canvasRect)

        var composed: CIImage
        switch effects.scaling {
        case .fill:
            composed = placed(scale: max(cw / iw, ch / ih)).cropped(to: canvasRect)
        case .fit:
            composed = placed(scale: min(cw / iw, ch / ih)).composited(over: background).cropped(to: canvasRect)
        case .center:
            composed = placed(scale: 1).composited(over: background).cropped(to: canvasRect)
        case .original:
            let fg = placed(scale: min(cw / iw, ch / ih))
            if transparentBackground {
                composed = fg.composited(over: background).cropped(to: canvasRect)
            } else {
                let fillImg = placed(scale: max(cw / iw, ch / ih)).cropped(to: canvasRect)
                let blur = CIFilter.gaussianBlur()
                blur.inputImage = fillImg.clampedToExtent()
                blur.radius = Float(max(cw, ch) * 0.03)
                let dim = CIFilter.colorControls()
                dim.inputImage = blur.outputImage?.cropped(to: canvasRect)
                dim.brightness = -0.12
                let back = dim.outputImage ?? fillImg
                composed = fg.composited(over: back).cropped(to: canvasRect)
            }
        }
        let processed = effects.needsPixelProcessing ? EffectsPipeline.apply(effects, to: composed) : composed
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return EffectsPipeline.ciContext.createCGImage(processed, from: canvasRect, format: .RGBA8, colorSpace: cs)
    }
}
