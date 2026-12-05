import AppKit

/// Owns one desktop window per display plus the static (system) path.
/// Only displays with an active live/effect wallpaper have a window; everything else is a plain system desktop picture.
@MainActor
final class LiveWallpaperEngine {
    enum Mode { case window, system }

    struct Applied {
        var itemID: UUID
        var kind: MediaKind
        var effects: EffectSettings
        var mode: Mode
        var url: URL
        var layerURL: URL?
    }

    private let staticManager: StaticWallpaperManager
    private var windows: [String: DesktopWindow] = [:]
    private var applied: [String: Applied] = [:]
    private var generations: [String: Int] = [:]
    private var suspendReasons: Set<String> = []
    private var pointerTimer: Timer?
    private let displays: DisplayManager

    private(set) var performance: PerformanceProfile = .full
    /// Supplied by the app: current user preferences (loop, pause-when-obscured …).
    var settingsProvider: () -> AppSettings = { AppSettings() }

    init(paths: AppPaths, displays: DisplayManager) {
        self.staticManager = StaticWallpaperManager(paths: paths)
        self.displays = displays
    }

    // MARK: Apply

    func apply(item: WallpaperItem, url: URL, layerURL: URL?, effects: EffectSettings,
               display: DisplayInfo, screen: NSScreen, transition: TimeInterval) async throws {
        let id = display.id
        let gen = (generations[id] ?? 0) + 1
        generations[id] = gen

        let motionOn = effects.hasMotion && performance.allowMotion
        let needsWindow = item.kind == .video || motionOn || transition > 0.05

        // Same item already in a window: update in place (slider drags, speed changes …).
        if let win = windows[id], let a = applied[id], a.itemID == item.id, a.mode == .window, needsWindow {
            win.surface.update(effects: effects, performance: performance)
            applied[id]?.effects = effects
            win.fit(to: screen)
            updatePlaybackState()
            refreshPointerTimer()
            return
        }

        if !needsWindow {
            // Plain still image → real system wallpaper that survives quitting the app.
            try await staticManager.apply(item: item, url: url, effects: effects, screen: screen, display: display)
            guard generations[id] == gen else { return }
            removeWindow(id)
            applied[id] = Applied(itemID: item.id, kind: item.kind, effects: effects, mode: .system, url: url, layerURL: layerURL)
            refreshPointerTimer()
            return
        }

        let win = ensureWindow(for: id, screen: screen)
        let loop = settingsProvider().loopPlayback
        win.surface.show(item: item, url: url, layerURL: layerURL, effects: effects, performance: performance,
                         transition: transition, loop: loop, autoplay: true)
        win.orderFront(nil)
        applied[id] = Applied(itemID: item.id, kind: item.kind, effects: effects, mode: .window, url: url, layerURL: layerURL)
        updatePlaybackState()
        refreshPointerTimer()

        // A fading still image without motion is committed to the real desktop afterwards and the window is released.
        if item.kind == .image && !motionOn {
            let wait = UInt64((transition + 0.35) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: wait)
            guard generations[id] == gen else { return }
            do {
                try await staticManager.apply(item: item, url: url, effects: effects, screen: screen, display: display)
                guard generations[id] == gen else { return }
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard generations[id] == gen else { return }
                removeWindow(id)
                applied[id]?.mode = .system
            } catch {
                // Keep showing the window version if macOS refuses the system picture.
                throw error
            }
        }
    }

    private func ensureWindow(for id: String, screen: NSScreen) -> DesktopWindow {
        if let w = windows[id] { w.fit(to: screen); return w }
        let w = DesktopWindow(screen: screen, displayID: id)
        w.onOcclusionChange = { [weak self] in self?.updatePlaybackState() }
        windows[id] = w
        return w
    }

    // MARK: Removal

    private func removeWindow(_ id: String) {
        guard let w = windows.removeValue(forKey: id) else { return }
        w.close(tearingDown: true)
    }

    func remove(displayID id: String) {
        generations[id, default: 0] += 1
        removeWindow(id)
        applied[id] = nil
        refreshPointerTimer()
    }

    func removeAll() {
        for id in Array(windows.keys) { removeWindow(id) }
        for id in Array(generations.keys) { generations[id, default: 0] += 1 }
        applied.removeAll()
        refreshPointerTimer()
    }

    /// Display unplugged: drop windows for ids that no longer exist.
    func removeWindows(notIn present: Set<String>) {
        for id in Array(windows.keys) where !present.contains(id) { remove(displayID: id) }
    }

    func appliedItemID(for displayID: String) -> UUID? { applied[displayID]?.itemID }
    var hasActiveWindows: Bool { !windows.isEmpty }

    // MARK: Performance / suspension

    func setPerformance(_ p: PerformanceProfile) {
        guard p != performance else { return }
        performance = p
        for (id, win) in windows {
            if let a = applied[id] { win.surface.update(effects: a.effects, performance: p) }
        }
        updatePlaybackState()
        refreshPointerTimer()
    }

    func suspend(reason: String) {
        suspendReasons.insert(reason)
        updatePlaybackState()
    }

    func resume(reason: String, reloadPlayback: Bool) {
        suspendReasons.remove(reason)
        if reloadPlayback { for w in windows.values { w.surface.reloadPlayback() } }
        updatePlaybackState()
    }

    func reloadAllPlayback() { for w in windows.values { w.surface.reloadPlayback() }; updatePlaybackState() }

    /// Pauses video when asked to, when the performance profile says so, or when the desktop is covered.
    func updatePlaybackState() {
        let s = settingsProvider()
        let globalPause = !suspendReasons.isEmpty || performance.pausePlayback
        for (_, win) in windows {
            let obscuredPause = s.reduceWhenObscured && win.isObscured
            win.surface.setPlaying(!(globalPause || obscuredPause))
        }
    }

    // MARK: Pointer parallax (only while a parallax wallpaper is actually visible)

    private func refreshPointerTimer() {
        let needs = windows.values.contains { w in
            guard let a = applied[w.displayID] else { return false }
            return a.effects.hasMotion && performance.allowMotion && a.effects.motion.styles.contains(.parallax)
                && suspendReasons.isEmpty && !w.isObscured
        }
        if needs, pointerTimer == nil {
            let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.pollPointer() }
            }
            RunLoop.main.add(t, forMode: .common)
            pointerTimer = t
        } else if !needs, let t = pointerTimer {
            t.invalidate(); pointerTimer = nil
            for w in windows.values { w.surface.setPointer(.zero) }
        }
    }

    private func pollPointer() {
        let loc = NSEvent.mouseLocation
        for w in windows.values {
            let f = w.frame
            guard f.width > 1, f.height > 1 else { continue }
            let nx = min(max(((loc.x - f.minX) / f.width) * 2 - 1, -1), 1)
            let ny = min(max(((loc.y - f.minY) / f.height) * 2 - 1, -1), 1)
            w.surface.setPointer(CGPoint(x: nx, y: ny))
        }
    }

    // MARK: Quit

    /// Windows vanish when the app quits. For still images that are shown through a window (motion effects),
    /// bake the current look into the real desktop picture so the wallpaper survives.
    func commitStillWallpapersOnQuit() async {
        for (id, a) in applied where a.mode == .window && a.kind == .image {
            guard let screen = displays.screen(for: id), let info = displays.info(for: id) else { continue }
            var e = a.effects
            e.motion.enabled = false
            let item = WallpaperItem(id: a.itemID, name: "current", kind: .image, storedFileName: a.url.lastPathComponent, originalFileName: a.url.lastPathComponent)
            try? await staticManager.apply(item: item, url: a.url, effects: e, screen: screen, display: info)
        }
    }
}
