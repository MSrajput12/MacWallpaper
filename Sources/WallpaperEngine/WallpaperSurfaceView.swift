import AppKit
import AVFoundation
import QuartzCore

// MARK: - Content types

/// One piece of wallpaper content (image or video) living in its own root layer.
@MainActor
class SurfaceContent {
    let rootLayer = CALayer()
    let motionLayer = CALayer()
    var effects: EffectSettings
    var performance: PerformanceProfile
    var size: CGSize = .zero
    var scale: CGFloat = 2

    init(effects: EffectSettings, performance: PerformanceProfile) {
        self.effects = effects
        self.performance = performance
        rootLayer.masksToBounds = true
        rootLayer.addSublayer(motionLayer)
    }

    func layout(size: CGSize, scale: CGFloat) {
        self.size = size; self.scale = scale
        CATransaction.begin(); CATransaction.setDisableActions(true)
        rootLayer.frame = CGRect(origin: .zero, size: size)
        motionLayer.transform = CATransform3DIdentity
        motionLayer.frame = CGRect(origin: .zero, size: size)
        CATransaction.commit()
    }

    func update(effects: EffectSettings, performance: PerformanceProfile) {
        self.effects = effects; self.performance = performance
    }
    func setPlaying(_ on: Bool) {}
    func seek(to seconds: Double) {}
    func setPointer(_ p: CGPoint) {}
    func reloadPlayback() {}
    var currentTime: Double { 0 }
    var duration: Double { 0 }
    var isPlaying: Bool { false }
    func teardown() { rootLayer.removeFromSuperlayer() }

    var motionAllowed: Bool { effects.hasMotion && performance.allowMotion }
}

// MARK: Image

@MainActor
final class ImageSurfaceContent: SurfaceContent {
    private let url: URL
    private let layerURL: URL?
    private let matte: ColorSwatch?
    private var source: CGImage?
    private var foregroundSource: CGImage?
    private let backgroundLayer = CALayer()
    private let foregroundLayer = CALayer()
    private var renderTask: Task<Void, Never>?
    private var renderToken = 0
    private var pointer: CGPoint = .zero
    private var parallaxActive = false
    private var lastRenderKey = ""

    init(url: URL, layerURL: URL?, matte: ColorSwatch?, effects: EffectSettings, performance: PerformanceProfile) {
        self.url = url; self.layerURL = layerURL; self.matte = matte
        super.init(effects: effects, performance: performance)
        motionLayer.addSublayer(backgroundLayer)
        motionLayer.addSublayer(foregroundLayer)
        backgroundLayer.contentsGravity = .resize
        foregroundLayer.contentsGravity = .resize
        foregroundLayer.isHidden = true
    }

    override func layout(size: CGSize, scale: CGFloat) {
        super.layout(size: size, scale: scale)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        backgroundLayer.frame = motionLayer.bounds
        foregroundLayer.frame = motionLayer.bounds
        CATransaction.commit()
        render(force: false)
    }

    override func update(effects: EffectSettings, performance: PerformanceProfile) {
        super.update(effects: effects, performance: performance)
        render(force: false)
    }

    private func effectiveEffects() -> EffectSettings {
        var e = effects
        if !performance.allowPixelEffects { e.blur = 0; e.brightness = 0; e.contrast = 1; e.saturation = 1 }
        return e
    }

    private func render(force: Bool) {
        guard size.width > 1, size.height > 1 else { return }
        let e = effectiveEffects()
        let px = CGSize(width: size.width * scale * CGFloat(performance.renderScale),
                        height: size.height * scale * CGFloat(performance.renderScale))
        let key = "\(Int(px.width))x\(Int(px.height))|\(e.blur)|\(e.brightness)|\(e.contrast)|\(e.saturation)|\(e.scaling.rawValue)"
        if !force && key == lastRenderKey { applyMotion(); return }
        lastRenderKey = key
        renderToken += 1
        let token = renderToken
        renderTask?.cancel()
        let url = self.url, layerURL = self.layerURL, matte = self.matte
        let needSource = source == nil
        let needFG = foregroundSource == nil && effects.motion.styles.contains(.parallax) && layerURL != nil
        let cachedSource = source, cachedFG = foregroundSource
        let maxSide = Int(max(px.width, px.height).rounded(.up))
        renderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)  // coalesce slider drags
            if Task.isCancelled { return }
            let result: (CGImage?, CGImage?, CGImage?, CGImage?) = await Task.detached(priority: .userInitiated) {
                let src: CGImage? = needSource ? ImageLoader.cgImage(at: url, maxPixel: min(max(maxSide, 512), 7680)) : cachedSource
                var fg: CGImage? = cachedFG
                if needFG, let lu = layerURL { fg = ImageLoader.cgImage(at: lu, maxPixel: min(max(maxSide, 512), 7680)) }
                guard let s = src else { return (nil, nil, nil, nil) }
                let bg = ImageComposer.compose(source: s, canvas: px, effects: e, matte: matte)
                var fgOut: CGImage?
                if let f = fg { fgOut = ImageComposer.compose(source: f, canvas: px, effects: e, matte: nil, transparentBackground: true) }
                return (s, fg, bg, fgOut)
            }.value
            guard let self, !Task.isCancelled, self.renderToken == token else { return }
            if let s = result.0 { self.source = s }
            if let f = result.1 { self.foregroundSource = f }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            if let bg = result.2 { self.backgroundLayer.contents = bg }
            if let fg = result.3 { self.foregroundLayer.contents = fg; self.foregroundLayer.isHidden = false }
            CATransaction.commit()
            self.applyMotion()
        }
    }

    private func applyMotion() {
        let m = effects.motion
        let wantsParallax = motionAllowed && m.styles.contains(.parallax) && foregroundSource != nil
        parallaxActive = wantsParallax
        foregroundLayer.isHidden = !(wantsParallax || false) || foregroundLayer.contents == nil
        if motionAllowed {
            var flat = m
            flat.styles.remove(.parallax)
            if wantsParallax {
                // Parallax shares the zoom margin so edges stay covered.
                MotionAnimator.remove(from: backgroundLayer)
                MotionAnimator.remove(from: foregroundLayer)
                MotionAnimator.remove(from: motionLayer)
                if flat.styles.isEmpty { motionLayer.transform = CATransform3DIdentity }
                else { MotionAnimator.apply(flat, to: motionLayer, size: size) }
                applyParallax()
            } else {
                MotionAnimator.apply(flat, to: motionLayer, size: size)
                backgroundLayer.transform = CATransform3DIdentity
                foregroundLayer.transform = CATransform3DIdentity
            }
        } else {
            MotionAnimator.remove(from: motionLayer)
            backgroundLayer.transform = CATransform3DIdentity
            foregroundLayer.transform = CATransform3DIdentity
        }
    }

    private func applyParallax() {
        var pm = effects.motion
        pm.styles = [.parallax]
        let g = MotionAnimator.geometry(for: pm, size: size)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        backgroundLayer.transform = MotionAnimator.parallaxTransform(pointer: pointer, depth: 0.35, geometry: g, direction: -1)
        foregroundLayer.transform = MotionAnimator.parallaxTransform(pointer: pointer, depth: 1.0, geometry: g, direction: -1)
        CATransaction.commit()
    }

    override func setPointer(_ p: CGPoint) {
        pointer = p
        if parallaxActive { applyParallax() }
    }

    override func teardown() {
        renderTask?.cancel()
        renderToken += 1
        MotionAnimator.remove(from: motionLayer)
        super.teardown()
    }
}

// MARK: Video

@MainActor
final class VideoSurfaceContent: SurfaceContent {
    private let url: URL
    private let loop: Bool
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var asset: AVURLAsset?
    private var compositionKey = ""
    private var wantsPlay = true
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private(set) var cachedDuration: Double = 0

    init(url: URL, loop: Bool, effects: EffectSettings, performance: PerformanceProfile) {
        self.url = url; self.loop = loop
        super.init(effects: effects, performance: performance)
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.black.cgColor
        motionLayer.addSublayer(playerLayer)
        setupPlayback(startAt: 0)
    }

    override func layout(size: CGSize, scale: CGFloat) {
        super.layout(size: size, scale: scale)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        playerLayer.frame = motionLayer.bounds
        CATransaction.commit()
        applyGravity()
        applyMotion()
    }

    private func applyGravity() {
        switch effects.scaling {
        case .fill: playerLayer.videoGravity = .resizeAspectFill
        case .fit, .original: playerLayer.videoGravity = .resizeAspect
        case .center:
            playerLayer.videoGravity = .resizeAspect
            if let track = asset?.tracks(withMediaType: .video).first {
                let n = track.naturalSize.applying(track.preferredTransform)
                let w = abs(n.width) / max(scale, 1), h = abs(n.height) / max(scale, 1)
                if w > 0, h > 0, w <= size.width, h <= size.height {
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    playerLayer.frame = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
                    CATransaction.commit()
                }
            }
        }
    }

    private func currentCompositionKey() -> String {
        let e = effects
        let applyFX = performance.allowPixelEffects && e.needsPixelProcessing
        return "\(applyFX ? "\(e.blur)|\(e.brightness)|\(e.contrast)|\(e.saturation)" : "-")|\(performance.maxFrameRate ?? 0)"
    }

    private func setupPlayback(startAt seconds: Double) {
        teardownPlayback()
        let asset = AVURLAsset(url: url)
        self.asset = asset
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = VideoComposition.make(asset: asset, effects: effects,
                                                      applyEffects: performance.allowPixelEffects,
                                                      maxFrameRate: performance.maxFrameRate)
        compositionKey = currentCompositionKey()
        let queue = AVQueuePlayer()
        queue.isMuted = !effects.audioEnabled
        queue.volume = Float(effects.volume)
        queue.automaticallyWaitsToMinimizeStalling = false
        queue.preventsDisplaySleepDuringVideoPlayback = false
        if loop {
            looper = AVPlayerLooper(player: queue, templateItem: item)
        } else {
            queue.insert(item, after: nil)
            queue.actionAtItemEnd = .pause
        }
        player = queue
        playerLayer.player = queue
        Task { [weak self] in
            if let d = try? await asset.load(.duration), d.isNumeric { self?.cachedDuration = d.seconds }
        }
        if seconds > 0.1 { queue.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        applyRate()
    }

    /// Swaps the Core Image composition on the live items (no player rebuild, so no black flash while a slider moves).
    private func applyComposition() {
        guard let asset else { return }
        let comp = VideoComposition.make(asset: asset, effects: effects,
                                         applyEffects: performance.allowPixelEffects,
                                         maxFrameRate: performance.maxFrameRate)
        compositionKey = currentCompositionKey()
        player?.currentItem?.videoComposition = comp
        for i in looper?.loopingPlayerItems ?? [] { i.videoComposition = comp }
        for i in player?.items() ?? [] { i.videoComposition = comp }
    }

    private func teardownPlayback() {
        looper?.disableLooping()
        looper = nil
        player?.pause()
        player?.removeAllItems()
        playerLayer.player = nil
        player = nil
    }

    private func applyRate() {
        guard let p = player else { return }
        let speed = Float(min(max(effects.playbackSpeed, 0.1), 4))
        p.defaultRate = speed
        p.isMuted = !effects.audioEnabled
        p.volume = Float(effects.volume)
        if wantsPlay { p.rate = speed } else { p.pause() }
    }

    override func update(effects: EffectSettings, performance: PerformanceProfile) {
        let oldKey = compositionKey
        super.update(effects: effects, performance: performance)
        if currentCompositionKey() != oldKey {
            applyComposition()
        }
        applyRate()
        applyGravity()
        applyMotion()
    }

    private func applyMotion() {
        if motionAllowed {
            var flat = effects.motion
            flat.styles.remove(.parallax)   // flat video has no depth information
            MotionAnimator.apply(flat, to: motionLayer, size: size)
        } else {
            MotionAnimator.remove(from: motionLayer)
        }
    }

    override func setPlaying(_ on: Bool) {
        wantsPlay = on
        applyRate()
    }

    override func seek(to seconds: Double) {
        player?.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Rebuilds the player (used after sleep/wake, which can leave the layer frozen).
    override func reloadPlayback() {
        setupPlayback(startAt: currentTime)
    }

    override var currentTime: Double {
        guard let t = player?.currentTime(), t.isNumeric else { return 0 }
        let s = t.seconds
        if cachedDuration > 0, loop { return s.truncatingRemainder(dividingBy: cachedDuration) }
        return s
    }
    override var duration: Double { cachedDuration }
    override var isPlaying: Bool { (player?.rate ?? 0) > 0 }

    override func teardown() {
        MotionAnimator.remove(from: motionLayer)
        teardownPlayback()
        asset = nil
        super.teardown()
    }
}

// MARK: - Surface view

/// Renders one wallpaper (image or video) with effects and motion. Used by the real desktop window
/// and by every in-app preview so previews match the final result.
@MainActor
final class WallpaperSurfaceView: NSView {
    private var content: SurfaceContent?
    private var retiring: [SurfaceContent] = []
    private var currentItemID: UUID?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { false }

    var itemID: UUID? { currentItemID }
    var currentTime: Double { content?.currentTime ?? 0 }
    var duration: Double { content?.duration ?? 0 }
    var isPlayingVideo: Bool { content?.isPlaying ?? false }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        content?.layout(size: bounds.size, scale: scale)
        for c in retiring { c.layout(size: bounds.size, scale: scale) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    func show(item: WallpaperItem, url: URL, layerURL: URL?, effects: EffectSettings, performance: PerformanceProfile,
              transition: TimeInterval, loop: Bool = true, autoplay: Bool = true) {
        let new: SurfaceContent
        switch item.kind {
        case .image:
            new = ImageSurfaceContent(url: url, layerURL: layerURL, matte: item.palette?.background,
                                      effects: effects, performance: performance)
        case .video:
            new = VideoSurfaceContent(url: url, loop: loop, effects: effects, performance: performance)
        }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        new.layout(size: bounds.size, scale: scale)
        guard let host = layer else { return }
        let old = content
        content = new
        currentItemID = item.id
        host.addSublayer(new.rootLayer)
        if !autoplay { new.setPlaying(false) }

        if let old, transition > 0.05 {
            retiring.append(old)
            new.rootLayer.opacity = 0
            CATransaction.begin()
            CATransaction.setAnimationDuration(transition)
            CATransaction.setCompletionBlock { [weak self] in
                Task { @MainActor in
                    old.teardown()
                    self?.retiring.removeAll { $0 === old }
                }
            }
            new.rootLayer.opacity = 1
            CATransaction.commit()
        } else {
            old?.teardown()
        }
    }

    func update(effects: EffectSettings, performance: PerformanceProfile) {
        content?.update(effects: effects, performance: performance)
    }

    func setPlaying(_ on: Bool) { content?.setPlaying(on) }
    func seek(to seconds: Double) { content?.seek(to: seconds) }
    func setPointer(_ p: CGPoint) { content?.setPointer(p) }
    func reloadPlayback() { content?.reloadPlayback() }

    func tearDown() {
        content?.teardown(); content = nil
        for c in retiring { c.teardown() }
        retiring.removeAll()
        currentItemID = nil
    }

    // MARK: Pointer tracking (in-app previews only; the desktop window ignores the mouse)

    var tracksPointer = false { didSet { updateTrackingAreas() } }
    private var pointerArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = pointerArea { removeTrackingArea(a); pointerArea = nil }
        guard tracksPointer else { return }
        let a = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a)
        pointerArea = a
    }

    override func mouseMoved(with event: NSEvent) {
        guard tracksPointer, bounds.width > 1, bounds.height > 1 else { return }
        let p = convert(event.locationInWindow, from: nil)
        let nx = min(max((p.x / bounds.width) * 2 - 1, -1), 1)
        let ny = min(max((p.y / bounds.height) * 2 - 1, -1), 1)
        setPointer(CGPoint(x: nx, y: ny))
    }

    override func mouseExited(with event: NSEvent) { setPointer(.zero) }
}
