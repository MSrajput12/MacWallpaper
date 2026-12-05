import Foundation
import QuartzCore
import CoreGraphics

/// Builds Core Animation motion (zoom / pan / Ken Burns) on a layer. Pure GPU compositing, no per-frame CPU work.
enum MotionAnimator {
    struct Geometry {
        var minScale: CGFloat
        var maxScale: CGFloat
        var ampX: CGFloat
        var ampY: CGFloat
        var hasZoom: Bool
        var hasPan: Bool
    }

    /// Cycle length in seconds for a 0...1 speed slider (slow → fast).
    static func cycleDuration(speed: Double) -> CFTimeInterval {
        let s = min(max(speed, 0), 1)
        return 70 - 60 * s   // 70 s … 10 s
    }

    /// Scale margin that guarantees the layer always covers its bounds.
    static func geometry(for m: MotionSettings, size: CGSize) -> Geometry {
        let margin = CGFloat(0.04 + 0.16 * min(max(m.intensity, 0), 1))
        let styles = m.styles
        let hasZoom = styles.contains(.zoomIn) || styles.contains(.zoomOut) || styles.contains(.kenBurns)
        let hasPan = styles.contains(.slowPan) || styles.contains(.horizontal) || styles.contains(.vertical)
            || styles.contains(.kenBurns) || styles.contains(.parallax)
        let maxS = 1 + margin
        let minS: CGFloat = hasZoom ? (hasPan ? 1 + margin * 0.5 : 1) : maxS
        let usable = hasZoom ? minS : maxS
        return Geometry(minScale: minS, maxScale: maxS,
                        ampX: size.width * (usable - 1) / 2, ampY: size.height * (usable - 1) / 2,
                        hasZoom: hasZoom, hasPan: hasPan)
    }

    static func remove(from layer: CALayer) {
        layer.removeAnimation(forKey: "mw.scale")
        layer.removeAnimation(forKey: "mw.tx")
        layer.removeAnimation(forKey: "mw.ty")
        layer.transform = CATransform3DIdentity
    }

    /// Applies animations for the non-parallax styles.
    static func apply(_ m: MotionSettings, to layer: CALayer, size: CGSize) {
        remove(from: layer)
        guard m.enabled, !m.styles.isEmpty, size.width > 1, size.height > 1 else { return }
        let g = geometry(for: m, size: size)
        let d = cycleDuration(speed: m.speed)
        let styles = m.styles

        func anim(_ keyPath: String, from: CGFloat, to: CGFloat, duration: CFTimeInterval) -> CABasicAnimation {
            let a = CABasicAnimation(keyPath: keyPath)
            a.fromValue = from; a.toValue = to
            a.duration = duration
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.isRemovedOnCompletion = false
            return a
        }

        // Static base scale so edges are never exposed.
        layer.transform = CATransform3DMakeScale(g.maxScale, g.maxScale, 1)

        if g.hasZoom {
            let zoomOut = styles.contains(.zoomOut) && !styles.contains(.zoomIn) && !styles.contains(.kenBurns)
            let from = zoomOut ? g.maxScale : g.minScale
            let to = zoomOut ? g.minScale : g.maxScale
            layer.add(anim("transform.scale", from: from, to: to, duration: d), forKey: "mw.scale")
        }
        if g.hasPan {
            if styles.contains(.horizontal) || styles.contains(.slowPan) || styles.contains(.kenBurns) {
                let dur = styles.contains(.horizontal) ? d * 0.7 : d * 1.3
                layer.add(anim("transform.translation.x", from: -g.ampX, to: g.ampX, duration: dur), forKey: "mw.tx")
            }
            if styles.contains(.vertical) || styles.contains(.kenBurns) || styles.contains(.slowPan) {
                let factor: CGFloat = styles.contains(.slowPan) ? 0.35 : 1
                let dur = styles.contains(.vertical) ? d * 0.8 : d * 1.7
                layer.add(anim("transform.translation.y", from: -g.ampY * factor, to: g.ampY * factor, duration: dur), forKey: "mw.ty")
            }
        }
    }

    /// Parallax offsets for a pointer position in -1...1 (x right, y up). `depth` 0 = background, 1 = foreground.
    static func parallaxTransform(pointer: CGPoint, depth: CGFloat, geometry g: Geometry, direction: CGFloat) -> CATransform3D {
        let tx = pointer.x * g.ampX * depth * direction
        let ty = pointer.y * g.ampY * depth * direction
        var t = CATransform3DMakeScale(g.maxScale, g.maxScale, 1)
        t = CATransform3DConcat(t, CATransform3DMakeTranslation(tx, ty, 0))
        return t
    }
}
