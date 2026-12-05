import Foundation
import CoreGraphics

enum PerceptualHasher {
    static func dHash(imageAt url: URL) -> UInt64? {
        guard let cg = MediaDecoding.thumbnailImage(at: url, maxPixel: 128) else { return nil }
        return dHash(cgImage: cg)
    }

    /// Hash of a frame taken at the middle of the video.
    static func dHash(videoAt url: URL) async -> UInt64? {
        guard let cg = await MediaDecoding.videoFrame(at: url, fraction: 0.5, maxPixel: 128) else { return nil }
        return dHash(cgImage: cg)
    }

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        return (a ^ b).nonzeroBitCount
    }

    /// Difference hash: 9x8 greyscale, one bit per horizontal neighbour comparison.
    static func dHash(cgImage: CGImage) -> UInt64? {
        let w = 9, h = 8
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let raw = ctx.data else { return nil }
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = raw.bindMemory(to: UInt8.self, capacity: w * h)
        var hash: UInt64 = 0
        var bit = 0
        for row in 0..<h {
            for col in 0..<(w - 1) {
                if px[row * w + col] > px[row * w + col + 1] { hash |= (UInt64(1) << UInt64(bit)) }
                bit += 1
            }
        }
        return hash
    }
}
