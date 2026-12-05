import ScreenSaver
import AVFoundation
import AppKit
import QuartzCore
import SwiftUI

/// macOS screen saver. Content and settings are copied in by the MacWallpaper app.
@objc(MacWallpaperSaverView)
final class MacWallpaperSaverView: ScreenSaverView {
    /// Override for in-app previews (otherwise the saver container directory is used).
    var contentDirectory: URL?

    private var config = SaverConfig()
    private var order: [SaverConfig.Item] = []
    private var index = 0
    private var currentLayer: CALayer?
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var timer: Timer?
    private let emptyLabel = CATextLayer()
    private static var screenCounter = 0
    private var screenIndex = 0

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        animationTimeInterval = 1.0
        screenIndex = MacWallpaperSaverView.screenCounter
        MacWallpaperSaverView.screenCounter += 1
    }

    /// Used by the in-app preview.
    static func makePreview(frame: NSRect, contentDirectory: URL) -> MacWallpaperSaverView? {
        guard let v = MacWallpaperSaverView(frame: frame, isPreview: true) else { return nil }
        v.contentDirectory = contentDirectory
        return v
    }

    /// Restarts the slideshow after the content or config changed.
    func reloadContent() {
        stopAnimation()
        startAnimation()
    }

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }

    private var baseDirectory: URL {
        contentDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacWallpaperSaver", isDirectory: true)
    }

    private func loadConfig() {
        let url = baseDirectory.appendingPathComponent("config.json")
        if let data = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(SaverConfig.self, from: data) { config = c }
        var list = config.items.filter { FileManager.default.fileExists(atPath: baseDirectory.appendingPathComponent($0.fileName).path) }
        if config.shuffle { list.shuffle() }
        if config.differentOnEachDisplay, !list.isEmpty {
            let r = screenIndex % list.count
            list = Array(list[r...] + list[..<r])
        }
        order = list
        index = 0
    }

    override func startAnimation() {
        super.startAnimation()
        loadConfig()
        guard !order.isEmpty else { showEmpty(); return }
        emptyLabel.removeFromSuperlayer()
        show(order[index], animated: false)
        timer?.invalidate()
        let interval = max(5, config.intervalSeconds)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.advance() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func stopAnimation() {
        super.stopAnimation()
        timer?.invalidate(); timer = nil
        player?.pause(); looper?.disableLooping(); looper = nil; player = nil
        currentLayer?.removeFromSuperlayer(); currentLayer = nil
    }

    override func animateOneFrame() { /* Core Animation drives everything. */ }

    private func advance() {
        guard order.count > 1 else { return }
        index = (index + 1) % order.count
        show(order[index], animated: true)
    }

    private func showEmpty() {
        emptyLabel.string = "Open MacWallpaper → Screen Saver to choose content"
        emptyLabel.fontSize = isPreview ? 9 : 22
        emptyLabel.alignmentMode = .center
        emptyLabel.foregroundColor = NSColor.white.withAlphaComponent(0.8).cgColor
        emptyLabel.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        emptyLabel.frame = CGRect(x: 0, y: bounds.midY - 14, width: bounds.width, height: 30)
        layer?.addSublayer(emptyLabel)
    }

    private func gravity() -> CALayerContentsGravity {
        switch config.scaling {
        case "fit", "original": return .resizeAspect
        case "center": return .center
        default: return .resizeAspectFill
        }
    }

    private func show(_ item: SaverConfig.Item, animated: Bool) {
        guard let host = layer else { return }
        let url = baseDirectory.appendingPathComponent(item.fileName)
        let new: CALayer
        if item.kind == "video" {
            let asset = AVURLAsset(url: url)
            let q = AVQueuePlayer()
            q.isMuted = config.muted || isPreview
            looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(asset: asset))
            let pl = AVPlayerLayer(player: q)
            pl.videoGravity = config.scaling == "fill" ? .resizeAspectFill : .resizeAspect
            player?.pause()
            player = q
            q.defaultRate = Float(min(max(config.playbackSpeed, 0.25), 2))
            q.rate = q.defaultRate
            new = pl
        } else {
            let l = CALayer()
            if let img = NSImage(contentsOf: url) {
                var rect = CGRect(origin: .zero, size: img.size)
                l.contents = img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }
            l.contentsGravity = gravity()
            new = l
        }
        new.frame = bounds
        new.masksToBounds = true
        let old = currentLayer
        currentLayer = new

        func finish() { old?.removeFromSuperlayer() }
        guard animated, config.transition != "none", old != nil else {
            host.addSublayer(new); finish(); return
        }
        switch config.transition {
        case "slide":
            host.addSublayer(new)
            let a = CABasicAnimation(keyPath: "position.x")
            a.fromValue = bounds.midX + bounds.width; a.toValue = bounds.midX; a.duration = 0.8
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            CATransaction.begin(); CATransaction.setCompletionBlock(finish)
            new.add(a, forKey: "slide"); CATransaction.commit()
        case "fadeThroughBlack":
            old?.opacity = 0
            let out = CABasicAnimation(keyPath: "opacity"); out.fromValue = 1; out.toValue = 0; out.duration = 0.7
            old?.add(out, forKey: "out")
            new.opacity = 0; host.addSublayer(new)
            let inn = CABasicAnimation(keyPath: "opacity"); inn.fromValue = 0; inn.toValue = 1; inn.duration = 0.7; inn.beginTime = CACurrentMediaTime() + 0.7
            inn.fillMode = .backwards
            new.opacity = 1; new.add(inn, forKey: "in")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { finish() }
        default:
            new.opacity = 0; host.addSublayer(new)
            CATransaction.begin(); CATransaction.setAnimationDuration(1.0); CATransaction.setCompletionBlock(finish)
            new.opacity = 1; CATransaction.commit()
        }
    }
}
