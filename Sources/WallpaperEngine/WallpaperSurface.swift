import SwiftUI
import AppKit

/// Observable playback state for a `WallpaperSurface` (preview controls bind to this).
@MainActor
final class SurfaceController: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isPlaying: Bool = true

    fileprivate weak var view: WallpaperSurfaceView?
    private var timer: Timer?

    func play() { isPlaying = true; view?.setPlaying(true) }
    func pause() { isPlaying = false; view?.setPlaying(false) }
    func toggle() { if isPlaying { pause() } else { play() } }
    func seek(to seconds: Double) { currentTime = seconds; view?.seek(to: seconds) }

    fileprivate func attach(_ v: WallpaperSurfaceView) {
        view = v
        timer?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let v = self.view else { return }
                self.currentTime = v.currentTime
                self.duration = v.duration
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    fileprivate func detach() {
        timer?.invalidate(); timer = nil; view = nil
    }

    deinit { timer?.invalidate() }
}

/// Real-time preview using exactly the same renderer as the desktop.
struct WallpaperSurface: NSViewRepresentable {
    let item: WallpaperItem
    let effects: EffectSettings
    var controller: SurfaceController?
    var autoplay = true
    var pointerParallax = true

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsManager

    func makeNSView(context: Context) -> WallpaperSurfaceView {
        let v = WallpaperSurfaceView(frame: .zero)
        v.tracksPointer = pointerParallax
        show(in: v)
        controller?.attach(v)
        if !autoplay { controller?.pause() }
        return v
    }

    func updateNSView(_ v: WallpaperSurfaceView, context: Context) {
        v.tracksPointer = pointerParallax
        if v.itemID != item.id {
            show(in: v)
            controller?.attach(v)
        } else {
            v.update(effects: effects, performance: .full)
        }
    }

    static func dismantleNSView(_ nsView: WallpaperSurfaceView, coordinator: ()) {
        nsView.tearDown()
    }

    private func show(in v: WallpaperSurfaceView) {
        v.show(item: item, url: library.url(for: item), layerURL: library.paths.layerURL(for: item),
               effects: effects, performance: .full, transition: 0,
               loop: settings.settings.loopPlayback, autoplay: autoplay)
    }
}
