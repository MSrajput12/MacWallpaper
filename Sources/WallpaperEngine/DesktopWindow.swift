import AppKit

/// Borderless window sitting between the system wallpaper and the desktop icons.
/// It is the supported way to render animated content "as" a wallpaper without private APIs.
@MainActor
final class DesktopWindow: NSWindow {
    let surface: WallpaperSurfaceView
    let displayID: String
    private(set) var isObscured = false
    private var occlusionObserver: NSObjectProtocol?
    var onOcclusionChange: (() -> Void)?

    init(screen: NSScreen, displayID: String) {
        surface = WallpaperSurfaceView(frame: CGRect(origin: .zero, size: screen.frame.size))
        self.displayID = displayID
        super.init(contentRect: NSRect(origin: .zero, size: screen.frame.size), styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        canHide = false
        animationBehavior = .none
        contentView = surface
        surface.autoresizingMask = [.width, .height]
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isObscured = !self.occlusionState.contains(.visible)
                self.onOcclusionChange?()
            }
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fit(to screen: NSScreen) {
        setFrame(screen.frame, display: true)
    }

    func close(tearingDown: Bool) {
        if let o = occlusionObserver { NotificationCenter.default.removeObserver(o); occlusionObserver = nil }
        onOcclusionChange = nil
        if tearingDown { surface.tearDown() }
        orderOut(nil)
        close()
    }

    deinit {
        if let o = occlusionObserver { NotificationCenter.default.removeObserver(o) }
    }
}
