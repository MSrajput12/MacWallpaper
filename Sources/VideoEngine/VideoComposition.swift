import Foundation
import AVFoundation
import CoreImage

/// Builds GPU video compositions (Core Image) for blur/colour effects and frame-rate capping.
enum VideoComposition {
    /// Returns nil when nothing needs processing (plain hardware-decoded playback is the cheapest path).
    static func make(asset: AVAsset, effects: EffectSettings, applyEffects: Bool, maxFrameRate: Int?) -> AVVideoComposition? {
        let needsFX = applyEffects && effects.needsPixelProcessing
        let needsCap = maxFrameRate != nil
        guard needsFX || needsCap else { return nil }
        let fx = effects
        let comp = AVMutableVideoComposition(asset: asset) { request in
            let src = request.sourceImage
            let out = needsFX ? EffectsPipeline.apply(fx, to: src) : src
            request.finish(with: out, context: nil)
        }
        if let fps = maxFrameRate, fps > 0 {
            comp.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        }
        return comp
    }
}
